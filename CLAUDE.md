# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Real-Time Zeus (RTZ) is an Arma 3 mod written in SQF that adds real-time strategy elements to the Zeus system, following the [ACE3 coding guidelines](https://ace3.acemod.org/wiki/development/coding-guidelines) and CBA's modular component structure — the same conventions ACE3 and ZEN use.

It runs on servers with several curators, large numbers of units, and with operations that last for several hours; players may connect and disconnect mid-mission. The units a curator spawns are local to that curator.

Some units will have their simulation manually disabled when the fight is happening elsewhere. These units typically do not need to be considered and do not need to be iterated over by this mod's various systems.

### Deployment profile

Facts every performance or locality decision should start from:

- **Listen server, no headless clients.** Server-side and client-side costs land on the same host and add up.
- **200–500 AI**, much of it out of contact at any moment. No ambient/civilian traffic.
- **Curators usually on opposing sides** (BLUFOR, OPFOR, Independent all see play). A per-side pass visits an entity once per *manned-curator side hostile to it* — two opposed sides cost nothing extra; only a genuine three-way doubles it.
- **Always-on displays:** unit/vehicle tags, supply lines, spot chevrons. Path planning is used sometimes and stays off by default.
- Settings run at their defaults. Selections of 24 infantry happen rarely; 32 vehicles essentially never.
- Profile with `RTZ_perf = true;` (see [docs/Testing.md](docs/Testing.md)).

## References

During development, you are encouraged to utilize online resources and websites, read Arma 3's source files, consult from other mods and repositories, and ask me questions.

Zeus Enhanced (ZEN), Community Base Addons (CBA), and LAMBS Danger FSM (LAMBS) are always loaded alongside RTZ and may be referenced directly. Any other well-structured Arma 3 mod is fair game as a reference too — ACE3 is a great example.

## Architecture

- [docs/Architecture.md](docs/Architecture.md): component layers, dependency rules, skeleton, the `core` drawing/streaming contracts, ZEN integration.
- [docs/Gotchas.md](docs/Gotchas.md): SQF/Arma traps that have bitten this codebase. Code comments cite it by section (`Gotchas §3`), so keep its numbering stable.
- [docs/Testing.md](docs/Testing.md): static checks, scripted tests, profiling, the in-game regression checklist.
- [docs/Roadmap.md](docs/Roadmap.md): known issues and planned work.
- Feature design rationale lives in each function's header comment, not in docs. Keep it short.

## Conventions

- Use the CBA/ACE3 macro family from `script_macros.hpp`: `GVAR`/`QGVAR`/`EGVAR`, `FUNC`/`EFUNC`, `LLSTRING`/`CSTRING`, `PREP`, etc. Never hand-roll `rtz_component_name` identifiers.
- One function per `fnc_*.sqf` file, registered in `XEH_PREP.hpp`.
- Update the component's `stringtable.xml` whenever adding user-facing text; `hemtt check` validates stringtables.
- Mind locality: orders are typically initiated on the curator's client and executed where the unit is local (CBA target events / remoteExec patterns already used throughout the codebase).
- To stop a `forEach` early, use `break`, and test at the **top** of the loop body. `exitWith` there exits only the current *iteration* — it is a `continue`. Three "stop at the first hit" parameters shipped written that way and were completely inert; see `docs/Gotchas.md` §2. For a pure existence test prefer `findIf`, which short-circuits natively.
- Anything that runs per tick or per frame is a **multi-hour** cost here (see Overview above): give every `waitUntilAndExecute` a timeout, bound every long-lived HashMap, and keep `format`/`str` off paths that run per entity per tick — cache the finished string instead.

## Environment & Verification

- Building/linting uses [HEMTT](https://hemtt.dev) (`winget install BrettMayson.HEMTT`): `hemtt check` must pass with no warnings before committing; `hemtt check --pedantic` for extra hints.
- `hemtt check` cannot see function names inside config strings, nor any engine behaviour. Say plainly what was verified statically versus what still needs an in-game test, and add the latter to the checklist in `docs/Testing.md`.
- Line endings are LF everywhere (enforced by `.gitattributes`).
