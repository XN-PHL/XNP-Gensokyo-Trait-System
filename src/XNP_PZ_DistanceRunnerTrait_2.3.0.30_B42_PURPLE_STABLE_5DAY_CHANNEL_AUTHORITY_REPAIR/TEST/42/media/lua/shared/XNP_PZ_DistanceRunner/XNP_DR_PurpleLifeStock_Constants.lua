XNP_PZ_DistanceRunner = XNP_PZ_DistanceRunner or {}

local Constants = {
    REGISTRY_NAMESPACE = "XNP_PurpleLifeStockBackupRegistry_v1",
    REGISTRY_VERSION = 4,
    SNAPSHOT_SCHEMA = "XNP_PURPLE_LIFE_STOCK_SNAPSHOT_V1",
    TOKEN_SCHEMA = "XNP_PURPLE_LIFE_STOCK_TOKEN_V1",
    MIGRATION_MARKER = "XNP_0560720_PurpleTraitObjectSnapshotMigration",
    PREVIOUS_MIGRATION_MARKER = "XNP_0560719_PurpleCanonicalSnapshotMigration",
    LEGACY_MIGRATION_MARKER = "XNP_0560718_PurpleInteractionRespawnMigration",

    RECORDER_ITEM = "XNP_PZ_DistanceRunner.PurpleLifeStockRecorder",
    BACKUP_ITEM = "XNP_PZ_DistanceRunner.PurpleLifeStockBackup",
    PURPLE_TRAIT = "XNPPhoenixTrait:XNPPurplePhoenix",

    LINEAGE_MODDATA_KEY = "XNP_PurpleLifeStock_LineageId_v1",
    ITEM_SNAPSHOT_ID_KEY = "xnp_snapshot_id",
    ITEM_SCHEMA_KEY = "xnp_schema_version",
    ITEM_LINEAGE_KEY = "xnp_lineage_id",
    ITEM_CREATED_GAME_TIME_KEY = "xnp_created_game_time",
    ITEM_SOURCE_KEY = "xnp_snapshot_source",
    ITEM_CHECKSUM_KEY = "xnp_snapshot_checksum",
    ITEM_TOKEN_ID_KEY = "xnp_token_id",
    ITEM_ISSUED_SOURCE_KEY = "xnp_issued_source",
    ITEM_CONSUMED_KEY = "xnp_consumed",
    ITEM_VALID_KEY = "xnp_token_valid",
    ITEM_MIGRATION_KEY = "xnp_0560719_migrated",
    ITEM_INVALID_REASON_KEY = "xnp_invalid_reason",

    RECORD_ITEM_SCHEMA_VERSION = 4,
    RECORD_ITEM_SCHEMA_KEY = "schema_version",
    RECORD_ITEM_RECORD_ID_KEY = "record_id",
    RECORD_ITEM_STORAGE_ID_KEY = "storage_id",
    RECORD_ITEM_SNAPSHOT_ID_KEY = "snapshot_id",
    RECORD_ITEM_TOKEN_ID_KEY = "token_id",
    RECORD_ITEM_INSTANCE_ID_KEY = "item_instance_id",
    RECORD_ITEM_CAPABILITY_ID_KEY = "restore_capability_id",
    RECORD_ITEM_OWNER_KEY = "owner_key",
    RECORD_ITEM_CONTENT_DIGEST_KEY = "content_digest",
    RECORD_ITEM_DISPLAY_NAME_KEY = "display_name",
    RECORD_ITEM_CREATED_REAL_MS_KEY = "created_real_ms",
    RECORD_ITEM_CONSUMED_KEY = "consumed",
    RECORD_ITEM_STATE_KEY = "record_state",
    RECORD_ITEM_LEGACY_AMBIGUOUS_KEY = "legacy_ambiguous",

    STATUS_ACTIVE = "ACTIVE_LIVING_BACKUP",
    STATUS_CLAIMABLE = "CLAIMABLE_AFTER_DEATH",
    STATUS_DELIVERED = "DELIVERED_TO_SUCCESSOR",
    STATUS_CLAIMED = "CLAIMED_BY_SUCCESSOR",

    SOURCE_MANUAL = "MANUAL",
    SOURCE_AUTO = "AUTO_WEEKLY",
    SOURCE_INITIAL = "INITIAL_BOOTSTRAP",
    SOURCE_DEATH_FINAL = "FINAL_DEATH_SNAPSHOT",
    SOURCE_DEATH_FALLBACK = "LAST_VALID_FALLBACK",
    ISSUED_STARTER = "STARTER",
    ISSUED_MANUAL = "MANUAL",
    ISSUED_WEEKLY = "WEEKLY",
    ISSUED_LEGACY = "LEGACY_MIGRATION",
    ISSUED_REHOME = "SUCCESSOR_REHOME_EXISTING_TOKEN",
    ISSUED_DEATH_AUTO = "DEATH_AUTO",
    DEATH_GATE_REPAIR_MIGRATION =
        "0.5.60.7.23_LifeStockDeathGateRepair",
    PER_RECORD_CLAIM_ISOLATION_MIGRATION =
        "2.3.0.17_PerRecordRestoreClaimIsolation",
    AUTO_INTERVAL_GAME_DAYS_DEFAULT = 7,
    MAXIMUM_INVENTORY_COPIES_DEFAULT = 1,

    RECORD_BOREDOM_POINTS_DEFAULT = 50,
    RECORD_UNHAPPINESS_POINTS_DEFAULT = 50,
    RECORD_ENDURANCE_POINTS_DEFAULT = 80,
    RECORD_HUNGER_POINTS_DEFAULT = 10,
    CRAFT_DURATION_SECONDS_DEFAULT = 4,
    RESTORE_DURATION_SECONDS_DEFAULT = 4,

    XNP_TRAIT_FULL_IDS = {
        "XNPDistanceRunnerTrait:XNPDistanceRunner",
        "XNPPhoenixTrait:XNPPurplePhoenix",
        "XNPBlueEcoBarrageTrait:XNPBlueEcoBarrage",
        "XNPFeastGuardianTrait:XNPFeastGuardian",
    },
}

XNP_PZ_DistanceRunner.PurpleLifeStockConstants = Constants
return Constants
