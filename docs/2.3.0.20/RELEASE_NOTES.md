# 2.3.0.20 Normal Game-Day Cooldowns Release Preparation

Build marker: `XNP_V2_2320_NORMAL_GAME_DAY_COOLDOWNS_RELEASE_PREP_O`

This revision replaces the new canonical cooldown paths for Purple Phoenix, Green independent barrage, and Red point use with game-world-age deadlines.

| Feature | Default | Scope | Start condition |
| --- | ---: | --- | --- |
| Purple Phoenix | 7 game days | Player record | Successful revive |
| Green barrage | 5 game days | Player | Successful independent activation |
| Red point | 2 game days | Player | Successful use |

Sandbox settings provide a 0 to 30 game-day range. Zero explicitly disables that individual cooldown.

The gameplay payload is byte-identical between Test and Stable after excluding their channel identity files. Neither channel was launched, uploaded to Steam Workshop, or tested in a live save during this release-preparation task.
