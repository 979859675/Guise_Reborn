package com.houvven.guise.xposed.config

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ModuleConfigBackupTest {

    @Test
    fun backupRoundTripPreservesPackageAndConfiguration() {
        val source = ModuleConfig(
            packageName = "com.example.target",
            enabled = true,
            brand = "smartisan",
            model = "OE106",
            imei = "123456789012345",
            longitude = 116.397,
            latitude = 39.908,
        )
        val backup = ModuleConfigBackup.fromEnabledConfigs(listOf(source))

        val restored = ModuleConfigBackup.decode(ModuleConfigBackup.encode(backup)).apps.single()

        assertEquals(source.packageName, restored.packageName)
        assertTrue(restored.config.enabled)
        assertEquals(source.brand, restored.config.brand)
        assertEquals(source.model, restored.config.model)
        assertEquals(source.imei, restored.config.imei)
        assertEquals(source.longitude, restored.config.longitude, 0.0)
        assertEquals(source.latitude, restored.config.latitude, 0.0)
        assertEquals("", restored.config.packageName)
    }

    @Test
    fun decodeRejectsUnsupportedVersionAndInvalidPackageName() {
        val unsupportedVersion = """{"format":"guise-app-config-backup","version":2,"createdAt":1,"apps":[{"packageName":"com.example.app","config":{}}]}"""
        val invalidPackage = """{"format":"guise-app-config-backup","version":1,"createdAt":1,"apps":[{"packageName":"../bad","config":{}}]}"""

        assertThrows(IllegalArgumentException::class.java) {
            ModuleConfigBackup.decode(unsupportedVersion)
        }
        assertThrows(IllegalArgumentException::class.java) {
            ModuleConfigBackup.decode(invalidPackage)
        }
    }
}
