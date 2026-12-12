const isClassTeacherConflict = require("./classTeacherConflict");

async function migrateBatchIndexes(Batch) {
    try {
        await Batch.createIndexes();
    } catch (error) {
        if (isClassTeacherConflict(error)) {
            throw new Error(
                "Duplicate active class-teacher assignments. Keep one active batch per teacher before starting the API.",
                { cause: error }
            );
        }
        throw error;
    }
    const indexes = await Batch.collection.indexes();
    if (indexes.some((index) => index.name === "batchName_1")) {
        try {
            await Batch.collection.dropIndex("batchName_1");
        } catch (error) {
            if (error.code !== 27 && error.codeName !== "IndexNotFound") throw error;
        }
    }
}

module.exports = migrateBatchIndexes;
