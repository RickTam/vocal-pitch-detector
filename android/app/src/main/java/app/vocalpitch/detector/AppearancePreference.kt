package app.vocalpitch.detector

enum class AppearancePreference(val storageValue: String, val title: String) {
    System("system", "跟随系统"),
    Light("light", "浅色"),
    Dark("dark", "深色"),
    ;

    companion object {
        fun fromStorage(value: String?): AppearancePreference {
            return entries.firstOrNull { it.storageValue == value } ?: System
        }
    }
}
