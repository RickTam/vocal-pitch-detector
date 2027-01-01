package app.vocalpitch.detector

enum class AppearancePreference(val storageValue: String, val title: Int) {
    System("system", R.string.system_theme),
    Light("light", R.string.light_theme),
    Dark("dark", R.string.dark_theme),
    ;

    companion object {
        fun fromStorage(value: String?): AppearancePreference {
            return entries.firstOrNull { it.storageValue == value } ?: System
        }
    }
}
