const mongoose = require("mongoose");

const isStandaloneTransactionError = (error) =>
  error?.name === "MongoServerError" &&
  error.code === 20 &&
  error.message === "Transaction numbers are only allowed on a replica set member or mongos";

/**
 * Executes `fn(session)` inside a MongoDB transaction when connected to a replica set or mongos.
 * Uses standalone cleanup only for MongoDB's explicit transaction rejection.
 * Unit tests with disconnected model mocks run without a session.
 */
async function runInTransaction(fn) {
  if (mongoose.connection?.readyState !== 1) {
    // Controller unit tests use model mocks without a database connection.
    if (process.env.NODE_TEST_CONTEXT) return fn(null);
    throw new Error("Database connection is unavailable");
  }

  const session = await mongoose.startSession();
  let result;
  let operationCompleted = false;
  try {
    await session.withTransaction(async () => {
      operationCompleted = false;
      result = await fn(session);
      operationCompleted = true;
    });
    return result;
  } catch (error) {
    // MongoDB does not send startTransaction until the first session operation.
    if (operationCompleted || !isStandaloneTransactionError(error)) throw error;
  } finally {
    await session.endSession().catch(() => {});
  }
  return fn(null);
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
      try {
        await task();
      } catch (error) {
        logCleanupErrors([error]);
        throw error;
      }
    }
    return;
  }

  const results = await Promise.allSettled(tasks.map(async (task) => task()));
  const failures = results.filter((result) => result.status === "rejected");
  const errors = failures.map(({ reason }) => reason);
  if (errors.length > 0) logCleanupErrors(errors);
  if (errors.length > 1) throw new AggregateError(errors, "Multiple cleanup writes failed");
  if (errors.length === 1) throw errors[0];
}

function logCleanupErrors(errors) {
  console.error("Cleanup writes failed", errors.map((error) => ({
    name: error?.name,
    code: error?.code,
  })));
}

module.exports = { runInTransaction, runCleanupWrites };
