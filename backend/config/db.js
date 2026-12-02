const mongoose = require("mongoose");
const Batch = require("../models/Batch");
const migrateBatchIndexes = require("../utils/migrateBatchIndexes");

const connectDB = async () => {
    try {
        await mongoose.connect(process.env.MONGO_URI);
        await migrateBatchIndexes(Batch);

        console.log("MongoDB Connected");
    } catch (error) {
        console.log(error);
        process.exit(1);
    }
};

module.exports = connectDB;