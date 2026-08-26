# XNP Gensokyo Trait System 2.3.0.30

This release publishes the tested Project Zomboid Build 42 source channels and the Project Summer Car compatibility module used by the R30 closure run.

## Included source

- `SOURCE/XNP_Test_2.3.0.30`: test channel, Mod ID `XNP_PZ_DistanceRunnerTrait_Test`.
- `SOURCE/XNP_Stable_2.3.0.30`: stable channel, Mod ID `XNP_PZ_DistanceRunnerTrait`.
- `SOURCE/PSC_Compat_0.1.1`: Project Summer Car compatibility module, Mod ID `XNP_PZ_ProjectSummerCar_B42_Compat`.

The source archive intentionally excludes runtime saves, raw console logs, unattended-test harnesses, third-party mod assets, private machine paths, and credentials.

## Validation status

R30 completed all 437 configured sandbox options and 1,311 typed cases. Six representative engine-effect gates were proven, all six typed gates passed, the stable five-day run passed, and the PSC 0.1.1 compatibility route passed. The user-driven long-drive observation remains an advisory and is not represented as completed.

See `R30_RELEASE_VALIDATION_SUMMARY.md`, `SOURCE_PROVENANCE.md`, and `RELEASE_ADVISORIES.md` for the exact public claim boundary.