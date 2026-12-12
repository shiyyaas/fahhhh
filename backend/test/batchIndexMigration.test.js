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


test("class teacher uniqueness applies only to active batches with an assigned teacher", () => {
    const Batch = require("../models/Batch");
    const [keys, options] = Batch.schema.indexes().find(
        ([, definition]) => definition.name === "unique_active_class_teacher"
    );
    assert.deepEqual(keys, { classTeacher: 1 });
    assert.equal(options.unique, true);
    assert.deepEqual(options.partialFilterExpression, {
        isActive: true,
        classTeacher: { $type: "objectId" },
    });
});

test("batch index migration reports existing conflicting assignments", async () => {
    const duplicate = Object.assign(new Error("duplicate key"), {
        code: 11000,
        keyPattern: { classTeacher: 1 },
    });
    const Batch = { async createIndexes() { throw duplicate; } };

    await assert.rejects(migrateBatchIndexes(Batch), {
        message: /Duplicate active class-teacher assignments/,
        cause: duplicate,
    });
});
