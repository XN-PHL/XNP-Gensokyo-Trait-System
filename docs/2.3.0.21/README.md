# XNP 2.3.0.21 Test/Stable cooldown split

Version: `2.3.0.21`  
Build marker: `XNP_V2_2321_TEST_INSTANT_STABLE_NORMAL_COOLDOWN_SPLIT_P`

This release publishes two local channels with identical cooldown business logic and identical Sandbox keys/ranges. Only the three channel defaults differ:

| Channel | Purple | Green | Red |
| --- | ---: | ---: | ---: |
| Test | 0 game days | 0 game days | 0 game days |
| Stable | 7 game days | 5 game days | 2 game days |

All three options remain configurable from `0` to `30` game days. Zero is a zero-delay cooldown, not unlimited automatic Purple revival. Purple auto-rearm remains disabled and its `0.12` threshold is unchanged.

The included evidence covers Kahlua syntax, the 2321 default split, the Stable 2320 cooldown regression, the 2319 Purple UI regression, and the 2318 performance regression. Real-game validation and any Steam Workshop upload remain manual user actions.
