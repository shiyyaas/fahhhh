const ipEmailBuckets = new Map();
const accountBuckets = new Map();
const ipBuckets = new Map();

const pruneExpired = (map, now, timestampKey = "resetAt") => {
    if (map.size <= 10000) return;
    for (const [key, entry] of map) {
        if ((entry[timestampKey] || 0) <= now) {
            map.delete(key);
        }
    }
};

const rejectTooManyRequests = (res, retryAfterMs) => {
    const retryAfterSec = Math.max(Math.ceil(retryAfterMs / 1000), 1);
    res.setHeader("Retry-After", String(retryAfterSec));
    return res.status(429).json({
        success: false,
        message: "Too many requests. Please try again later.",
    });
};

const createRateLimit = ({
    windowMs = 15 * 60 * 1000,
    maxPerIpEmail = 10,
    maxPerIp = 100,
    accountBackoffThreshold = 5,
    baseBackoffMs = 2000,
    maxBackoffMs = 15 * 60 * 1000,
    resetOnSuccess = true,
    resetOnSuccessPath = null,
} = {}) => (req, res, next) => {
    const now = Date.now();
    const ip = req.ip || req.socket?.remoteAddress || "unknown";
    const rawEmail = req.body && typeof req.body.email === "string" ? req.body.email : "";
    const email = rawEmail.length <= 254 ? rawEmail.trim().toLowerCase() : "";

    // 1. High per-IP flood ceiling (prevents email-rotation spam without locking campus NATs)
    let ipBucket = ipBuckets.get(ip);
    if (!ipBucket || ipBucket.resetAt <= now) {
        ipBucket = { count: 0, resetAt: now + windowMs };
        ipBuckets.set(ip, ipBucket);
    }
    ipBucket.count += 1;
    if (ipBucket.count > maxPerIp) {
        return rejectTooManyRequests(res, ipBucket.resetAt - now);
    }

    let ipEmailKey = null;
    if (email) {
        // 2. Per-(IP + normalized email) limit
        ipEmailKey = `${ip}::${email}`;
        let pairBucket = ipEmailBuckets.get(ipEmailKey);
        if (!pairBucket || pairBucket.resetAt <= now) {
            pairBucket = { count: 0, resetAt: now + windowMs };
            ipEmailBuckets.set(ipEmailKey, pairBucket);
        }
        pairBucket.count += 1;
        if (pairBucket.count > maxPerIpEmail) {
            return rejectTooManyRequests(res, pairBucket.resetAt - now);
        }

        // 3. Per-account exponential backoff (defends against distributed attacks on one account)
        let accBucket = accountBuckets.get(email);
        if (!accBucket || accBucket.resetAt <= now) {
            accBucket = { count: 0, blockedUntil: 0, resetAt: now + windowMs };
            accountBuckets.set(email, accBucket);
        }
        if (accBucket.blockedUntil > now) {
            return rejectTooManyRequests(res, accBucket.blockedUntil - now);
        }
        accBucket.count += 1;
        if (accBucket.count >= accountBackoffThreshold) {
            const exponent = accBucket.count - accountBackoffThreshold;
            const delayMs = Math.min(maxBackoffMs, baseBackoffMs * (2 ** exponent));
            accBucket.blockedUntil = now + delayMs;
        }
    }

    if (
        resetOnSuccess &&
        (!resetOnSuccessPath || req.path === resetOnSuccessPath) &&
        email &&
        typeof res.on === "function"
    ) {
        res.on("finish", () => {
            if (res.statusCode >= 200 && res.statusCode < 300) {
                ipEmailBuckets.delete(ipEmailKey);
                accountBuckets.delete(email);
            }
        });
    }

    pruneExpired(ipBuckets, now);
    pruneExpired(ipEmailBuckets, now);
    pruneExpired(accountBuckets, now);

    return next();
};

exports.createRateLimit = createRateLimit;

exports.resetRateLimits = () => {
    ipEmailBuckets.clear();
    accountBuckets.clear();
    ipBuckets.clear();
};

exports.authRateLimit = createRateLimit({
    windowMs: 15 * 60 * 1000,
    maxPerIpEmail: 10,
    maxPerIp: 100,
    accountBackoffThreshold: 5,
    baseBackoffMs: 2000,
    maxBackoffMs: 15 * 60 * 1000,
    resetOnSuccessPath: "/login",
});
