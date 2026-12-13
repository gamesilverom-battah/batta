# R8 كان يشيل كود قاعدة بيانات WorkManager (تستخدمها إعلانات Google)، فاللعبة تقفل أول ما تفتح:
# "Failed to create an instance of androidx.work.impl.WorkDatabase"
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.** { *; }
-dontwarn androidx.work.**
