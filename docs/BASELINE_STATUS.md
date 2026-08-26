# Baseline Status - 2.3.0.30

The current release baseline consists of the exact canonical source trees compared with the R30 runtime deployment profiles:

```text
VERSION=2.3.0.30
BUILD_MARKER=XNP_V2_2330_PURPLE_STABLE_5DAY_CHANNEL_AUTHORITY_REPAIR_Z
TEST_MOD_ID=XNP_PZ_DistanceRunnerTrait_Test
STABLE_MOD_ID=XNP_PZ_DistanceRunnerTrait
PSC_COMPAT_VERSION=0.1.1
R30_STATUS=R30_EVIDENCE_CLOSURE_PASS
RELEASE_STATUS=PASS_WITH_ADVISORIES
BLOCKER=NONE
```

Recursive provenance comparisons reported zero differences for Test, Stable, and PSC source trees. The public repository excludes raw evidence, runtime saves, test harnesses, private paths, and third-party assets.

The historical `0.5.60.6.11 RC4` baseline remains preserved under versioned `src/` and `history/` paths. It is no longer the current baseline and must not be substituted for 2.3.0.30.

Treat every versioned `src/` directory as immutable after publication. Future work belongs in a new version directory and must retain explicit Test/Stable channel separation.