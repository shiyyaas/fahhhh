const isClassTeacherConflict = (error) =>
    error?.code === 11000 && (error.keyPattern?.classTeacher === 1 ||
        error.message?.includes("index: unique_active_class_teacher "));

module.exports = isClassTeacherConflict;
