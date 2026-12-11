const mongoose = require("mongoose");

const isTransactionUnsupported = (error) => {
  if (!error) return false;
  const message = String(error.message || "");
  return (
    error.code === 20 ||
    error.codeName === "IllegalOperation" ||
    /Transaction numbers are only allowed on a replica set|replica set|startTransaction|ClientSession/i.test(
      message
    )
  );
};

/**
 * Executes `fn(session)` inside a MongoDB transaction when connected to a replica set or mongos.
 * Falls back to `fn(null)` when Mongoose is not connected (e.g. unit-test mocks) or when running
 * against a standalone MongoDB instance that does not support transactions.
 */
async function runInTransaction(fn) {
  if (
    !mongoose.connection ||
    mongoose.connection.readyState !== 1 ||
    typeof mongoose.startSession !== "function"
  ) {
    return fn(null);
  }

  let session;
  try {
    session = await mongoose.startSession();
  } catch (error) {
    if (isTransactionUnsupported(error)) {
      return fn(null);
    }
    throw error;
  }

  try {
    let result;
    await session.withTransaction(async () => {
      result = await fn(session);
    });
    return result;
  } catch (error) {
    if (isTransactionUnsupported(error)) {
      return fn(null);
    }
    throw error;
  } finally {
    await session.endSession().catch(() => {});
  }
}

/**
 * Runs an array of zero-argument async cleanup callbacks:
 * - Serially when inside a MongoDB `session` (a ClientSession does not support concurrent ops).
 * - Concurrently with `Promise.allSettled` when `session` is null (standalone fallback), so a
 *   rejection in one cleanup write does not skip sibling cleanup writes.
 */
async function runCleanupWrites(session, tasks) {
  if (session) {
    for (const task of tasks) {
      await task();
    }
    return;
  }

  const results = await Promise.allSettled(tasks.map((task) => task()));
  const failure = results.find((result) => result.status === "rejected");
  if (failure) {
    throw failure.reason;
  }
}

module.exports = { runInTransaction, runCleanupWrites };
