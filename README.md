# AOSPA KernelSU LKM Builder — Marble

[![KernelSU LKM](https://github.com/tekocheng/aospa-lkm-builder/actions/workflows/build-lkm.yml/badge.svg?branch=main)](https://github.com/tekocheng/aospa-lkm-builder/actions/workflows/build-lkm.yml)

A GitHub Actions builder for **KernelSU and NoMount Loadable Kernel Modules (LKM)** on the AOSPA kernel for **Xiaomi marble** (POCO F5 / Redmi Note 12 Turbo).

This repository is intentionally LKM-only. It does not build or package a kernel Image, boot.img, AnyKernel3 ZIP, or flashable kernel installer.

## KernelSU variants

Run **Actions → KernelSU LKM → Run workflow**, select the AOSPA source branch (`calcite` by default, `beryl`, or `vauxite`), then select one KernelSU variant — or `All` to build all five variants in parallel. **KernelSU-Official is the default**; the other four are optional alternatives:

| Workflow choice | Upstream repository | Tracked branch | Build output |
| --- | --- | --- | --- |
| `KernelSU-Official` **(default)** | [tiann/KernelSU](https://github.com/tiann/KernelSU) | `main` | `kernelsu.ko` |
| `KOWX712` | [KOWX712/KernelSU](https://github.com/KOWX712/KernelSU) | `master` | `kernelsu.ko` |
| `BakaSU` | [Baka-SU/BakaSU](https://github.com/Baka-SU/BakaSU) | `main` | `kernelsu.ko` |
| `SukiSU-Nova` | [SukiSU-Nova/SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova) | `main` | `kernelsu.ko` |
| `KernelSU-Next` | [KernelSU-Next/KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next) | `dev` | `kernelsu.ko` |
| `All` | Builds all five variants above in a parallel matrix (`fail-fast: false`) | Per variant | Separate artifact per variant |

Each choice is mapped to an upstream repository and branch in the workflow. By default no commit or tag is pinned: every run builds the latest head of that branch, and the resolved commit is recorded in `build-info.txt`. You can optionally override the ref with `ksu_ref` (single-variant runs only) or `nomount_ref` to rebuild or bisect a specific commit, tag, or branch.

> These are alternative KernelSU implementations. Build and use only one variant at a time; do not mix their kernel modules or manager applications.

## NoMount companion LKM

NoMount is built as a **companion LKM** by default (`include_nomount: true`) in the same run as the selected KernelSU variant. It is not another KernelSU choice and does not replace KernelSU. The workflow uses the latest [maxsteeel/nomount](https://github.com/maxsteeel/nomount) (or an optional `nomount_ref`), applies its kernel setup, enables `CONFIG_NOMOUNT=m`, and produces `nomount.ko` alongside `kernelsu.ko`.

Uncheck `include_nomount` if you want to build `kernelsu.ko` only. When enabled, both modules are required outputs and their `vermagic` strings are verified to match.

## Run a build

1. Open the repository's **Actions** tab.
2. Select **KernelSU LKM**.
3. Click **Run workflow**.
4. Choose `calcite` (default), `beryl`, or `vauxite` as the AOSPA source branch.
5. Choose the desired KernelSU variant (or `All` to build all five in parallel).
6. Optionally toggle `include_nomount`, set custom `ksu_ref`/`nomount_ref` overrides, or enable `notify_telegram`.
7. Wait for the job(s) to finish and download the artifact(s).

The artifact name includes the selected variant, for example `kernelsu-lkm-KOWX712`.

Each artifact contains:

- `kernelsu.ko` — the selected KernelSU LKM.
- `nomount.ko` — the NoMount companion LKM (when `include_nomount` is enabled).
- `build-info.txt` — build type, selected variant, resolved KernelSU and NoMount commits, KernelSU version, module sizes, `vermagic` strings, `SHA256` checksums, selected AOSPA branch, builder commit, toolchain, and source revisions.
- `resolved-manifest.xml` — exact Repo project revisions synchronized for that run.

## Build environment

- Device target: `marble`.
- Manifest: `manifest.xml` in this repository ([tekocheng/aospa-lkm-builder](https://github.com/tekocheng/aospa-lkm-builder)).
- Kernel source: [aospa-shadedark/android_kernel_xiaomi_sm8450](https://github.com/aospa-shadedark/android_kernel_xiaomi_sm8450), selectable branch `calcite` (default), `beryl`, or `vauxite`.
- Marble device kernel tree: [aospa-shadedark/android_device_xiaomi_marble-kernel](https://github.com/aospa-shadedark/android_device_xiaomi_marble-kernel), synced on the same selected branch (`calcite`, `beryl`, or `vauxite`).
- Runner: GitHub-hosted Ubuntu 22.04.
- Compiler: Clang `clang-r596125`.
- Python: `3.12`.
- Build mode: `./build.sh marble --only-lkm`.
- KernelSU config: `CONFIG_KSU=m`.
- NoMount config: `CONFIG_NOMOUNT=m`.
- Clang is cached between runs; common setup and Repo synchronization are maintained in a local composite action.

The workflow validates that `out/kernelsu.ko` (and `out/nomount.ko` when `include_nomount` is enabled) exist, are non-empty, have matching `vermagic`, and have their expected kernel configs (`CONFIG_KSU=m`, and `CONFIG_NOMOUNT=m` when enabled) active before uploading. A missing module or disabled configuration causes the job to fail.

## Source layout

```text
.
├── .github/
│   ├── actions/
│   │   └── setup-build/
│   │       └── action.yml
│   ├── workflows/
│   │   ├── build-lkm.yml
│   │   ├── cleanup.yml
│   │   └── validate.yml
│   └── dependabot.yml
├── android_kernel_xiaomi_sm8450/
│   ├── build.sh
│   └── scripts/
│       └── setlocalversion
├── scripts/
│   ├── notify-telegram.sh
│   ├── validate.sh
│   └── write-build-info.sh
├── manifest.xml
└── README.md
```

## Compatibility notes

- An LKM is built against the kernel source and configuration synchronized during that workflow run. It is not a universal module.
- The workflow does not build the matching kernel Image. Use a compatible AOSPA marble kernel separately.
- Compare `build-info.txt` and `resolved-manifest.xml` with the kernel build you intend to use. If the kernel source, configuration, symbol versions, or relevant toolchain differ, rebuild the LKM against the matching source state.
- The five KernelSU variants are alternatives, not add-ons to install together. NoMount is built separately as the companion LKM for the selected variant.
- This repository builds the selected KernelSU LKM and NoMount LKM; it does not package manager APKs or flashable ZIPs.

## Updating variants

Sources are not pinned, so there is nothing to bump: each run builds the latest upstream branch head. To add a variant, add a case in **Resolve KernelSU variant** with its repository and branch, and make sure its `kernel/setup.sh` accepts a branch name.

If a build breaks after an upstream change, compare the commits recorded in `build-info.txt` between a good and a bad run.

## Telegram notifications

The workflow has an optional **Notify Telegram** checkbox (unchecked by default). Enable it when starting a run to send a message when the build succeeds, fails, or is cancelled. Forks can leave it unchecked and build normally. When enabled, add two repository secrets (Settings, Secrets and variables, Actions): `TELEGRAM_BOT_TOKEN` (from @BotFather) and `TELEGRAM_CHAT_ID` (your chat or channel ID; send the bot a message first). Without the secrets the step is skipped. On a successful build, the workflow also packages the modules and metadata into a ZIP and uploads it as a Telegram document (set repository variable `TELEGRAM_SEND_ZIP=false` to send text only). The message names the source branch and KernelSU variant. A successful build shows the app link of the selected variant with the numeric KernelSU version printed during the build (falling back to the short commit `(g<8 hex>)`), the NoMount commit (when enabled), the module `vermagic`, and a modules-only reminder; change a link in the `apk=` line of its variant in the *Resolve KernelSU variant* step. A failed or cancelled build (or an oversized/failed ZIP upload) includes the run link for logs or downloads. A failed notification never fails the build.

## Cleanup workflow

**Cleanup Workflow Runs** can be started manually from Actions. It manages completed GitHub Actions run history according to its configured retention mode. It does not delete source code or releases.

## Credits

- AOSPA ShadeDark kernel and build infrastructure contributors.
- The maintainers of [KernelSU Official](https://github.com/tiann/KernelSU), [KOWX712/KernelSU](https://github.com/KOWX712/KernelSU), [BakaSU](https://github.com/Baka-SU/BakaSU), [SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova), and [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next).
- [NoMount](https://github.com/maxsteeel/nomount) upstream maintainers.

## Disclaimer

For development and testing. Loading an incompatible kernel module can cause instability or boot problems. Verify device and kernel compatibility, keep a known-good recovery path, and make backups before making system-level changes.
