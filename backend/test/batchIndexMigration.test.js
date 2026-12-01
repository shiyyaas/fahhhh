const assert = require("node:assert/strict");
const { test } = require("node:test");
const migrateBatchIndexes = require("../utils/migrateBatchIndexes");

test("batch index migration drops the legacy unique index", async () => {
    const calls = [];
    const Batch = {
        async createIndexes() {
            calls.push("createIndexes");
        },
        collection: {
            async indexes() {
                calls.push("indexes");
                return [{ name: "_id_" }, { name: "batchName_1" }];
            },
            async dropIndex(name) {
                calls.push(`dropIndex:${name}`);
            },
        },
    };

    await migrateBatchIndexes(Batch);

    assert.deepEqual(calls, [
        "createIndexes",
        "indexes",
        "dropIndex:batchName_1",
    ]);
});

test("batch index migration is safe when the legacy index is absent", async () => {
    let droppedIndex = false;
    const Batch = {
        async createIndexes() {},
        collection: {
            async indexes() {
                return [{ name: "_id_" }, { name: "batchName_1_department_1" }];
            },
            async dropIndex() {
                droppedIndex = true;
            },
        },
    };

    await migrateBatchIndexes(Batch);

    assert.equal(droppedIndex, false);
});
