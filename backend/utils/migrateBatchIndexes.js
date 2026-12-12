async function migrateBatchIndexes(Batch) {
    await Batch.createIndexes();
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
