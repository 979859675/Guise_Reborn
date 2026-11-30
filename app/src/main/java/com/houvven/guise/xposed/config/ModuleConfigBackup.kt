package com.houvven.guise.xposed.config

import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
internal data class ModuleConfigBackup(
    val format: String = FORMAT,
    val version: Int = VERSION,
    val createdAt: Long,
    val apps: List<ModuleConfigBackupEntry>,
) {
    companion object {
        const val FORMAT = "guise-app-config-backup"
        const val VERSION = 1
        const val MAX_APPS = 5_000

        private val json = Json {
            prettyPrint = true
            encodeDefaults = true
            ignoreUnknownKeys = true
        }

        fun fromEnabledConfigs(configs: List<ModuleConfig>): ModuleConfigBackup =
            ModuleConfigBackup(
                createdAt = System.currentTimeMillis(),
                apps = configs.map { config ->
                    ModuleConfigBackupEntry(
                        packageName = config.packageName,
                        config = config.copy(),
                    )
                },
            )

        fun decode(text: String): ModuleConfigBackup {
            require(text.length <= MAX_CHARS) { "Backup file is too large" }
            val backup = json.decodeFromString<ModuleConfigBackup>(text)
            require(backup.format == FORMAT) { "Not a Guise app configuration backup" }
            require(backup.version == VERSION) { "Unsupported backup version: ${backup.version}" }
            require(backup.apps.isNotEmpty()) { "Backup contains no app configurations" }
            require(backup.apps.size <= MAX_APPS) { "Backup contains too many app configurations" }
            require(backup.apps.all { PACKAGE_NAME_PATTERN.matches(it.packageName) }) {
                "Backup contains an invalid package name"
            }
            require(backup.apps.map { it.packageName }.distinct().size == backup.apps.size) {
                "Backup contains duplicate package names"
            }
            return backup
        }

        fun encode(backup: ModuleConfigBackup): String = json.encodeToString(backup)

        private const val MAX_CHARS = 10 * 1024 * 1024
        private val PACKAGE_NAME_PATTERN = Regex("[A-Za-z0-9._]+")
    }
}

@Serializable
internal data class ModuleConfigBackupEntry(
    val packageName: String,
    val config: ModuleConfig,
)
