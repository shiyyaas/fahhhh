async function migrateBatchIndexes(Batch) {
    await Batch.createIndexes();
    const indexes = await Batch.collection.indexes();
    if (indexes.some((index) => index.name === "batchName_1")) {
        await Batch.collection.dropIndex("batchName_1");
    }
}

module.exports = migrateBatchIndexes;
