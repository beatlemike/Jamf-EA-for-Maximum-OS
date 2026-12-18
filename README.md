<img src="Maximum%20OS%20EA%20Icon.png" alt="Maximum OS EA" width="128">

# Maximum OS
![platform][platform-Jamf-shield] ![language][language-zshell-shield] ![api][api-Jamf_Pro-shield]

**macOS** extension attributes and scripts for use in **Jamf** that report the newest macOS a Mac computer supports, and how many days it is behind its latest release, using the SOFA feed.

---

## Overview

| Script | Type | Uses SOFA | Saves Locally | Writes via API | Requires jq |
|--------|------|-----------|---------------|----------------|-------------|
| [Maximum OS EA.zsh](Maximum%20OS%20EA.zsh) | Extension Attribute | ✅ | ✅ | ❌ | ✅ |
| [Maximum OS EA API Population.zsh](Maximum%20OS%20EA%20API%20Population.zsh) | Script | ✅ | ❌ | ✅ | ✅ |
| [Maximum OS Days Since Release EA.zsh](Maximum%20OS%20Days%20Since%20Release%20EA.zsh) | Extension Attribute | ✅ | ❌ | ❌ | ✅ |
| [Maximum OS Days Since Release API.zsh](Maximum%20OS%20Days%20Since%20Release%20API.zsh) | Script | ✅ | ❌ | ✅ | ✅ |

---

## Table of Contents

- [What It Does](#what-it-does)
- [Where It Looks](#where-it-looks)
- [How It Works](#how-it-works)
- [Usage](#usage)
- [Notes for Developers](#notes-for-developers)

---

## What It Does

**Maximum OS EA**
- Looks up the Mac computer's model identifier in the SOFA feed
- Returns the newest macOS that supports it, with its latest release (e.g. `27 Golden Gate (27.3)`)
- Saves the result to a local inventory plist
- Falls back to the last saved result if SOFA can't be reached

**Maximum OS EA API Population**
- Pulls every computer's model identifier from Jamf Pro
- Runs the same SOFA lookup as the Maximum OS EA for each one
- Writes the result to EA 37 through the Jamf Pro API, so every computer has a value without waiting for inventory updates

**Maximum OS Days Since Release EA**
- Finds the latest release for the Mac computer's macOS major version in the SOFA feed
- Returns `0` if it's on any valid build of the latest release, or on a newer version (betas)
- Otherwise returns the number of days since the latest release came out
- Returns `999` if SOFA can't be reached or the version isn't found

**Maximum OS Days Since Release API**
- Pulls every computer's macOS version and build from Jamf Pro
- Runs the same days-since-release check as the EA for each one
- Writes the result to EA 197 through the Jamf Pro API

---

## Where It Looks

**SOFA feed (all scripts):**
```
https://sofa.macadmins.io/v2/macos_data_feed.json
```

**Maximum OS EA:**
- `/usr/sbin/sysctl -n hw.model`
- `/Library/Application Support/JAMF/ORG/MaxOS/Inventory.plist`
  - Key: `latest_os_supported`
  - Owner `root:wheel`, permissions `644`

**Maximum OS Days Since Release EA:**
- `/usr/bin/sw_vers` for version and build
- `/private/var/tmp/sofa/macos_data_feed.json` (cached SOFA feed)

**Jamf Pro API (API scripts):**
- `POST /api/v1/auth/token` and `/api/v1/auth/invalidate-token`
- `GET /api/v4/computers-inventory?section=HARDWARE` (Maximum OS EA API Population)
- `GET /api/v1/computers-inventory?section=GENERAL&section=OPERATING_SYSTEM` (Maximum OS Days Since Release API)
- `PATCH /api/v4/computers-inventory-detail/<id>` (both)

**Log files (API scripts):**
```
~/Library/Logs/ORG/SOFA_Based_Maximum_OS_EA_Population <date>.log
~/Library/Logs/ORG/SOFA Days Since Release API <date>.log
```

---

## How It Works

**Maximum OS EA**

1. **Get SOFA Data**
   - Pulls the SOFA feed into a variable with `curl` (nothing is downloaded to disk)
   - Gets the model identifier with `sysctl`

2. **Find the Maximum OS**
   - `getMaxSofaName` uses `jq` to walk `OSVersions` newest to oldest
   - Returns the first version whose `SupportedModels` list includes the model identifier
   - Flips the name around and adds that version's latest release, so `Golden Gate 27` becomes `27 Golden Gate (27.3)`

3. **Save or Fall Back**
   - If a name was found, writes it to `Inventory.plist` and sets its owner and permissions
   - If not, reads the last saved name from `Inventory.plist` instead

4. **Return the Result**
   - Echoes `<result>27 Golden Gate (27.3)</result>` for Jamf

**Maximum OS Days Since Release EA**

1. **Get SOFA Data**
   - Downloads the SOFA feed to `/private/var/tmp/sofa`
   - Gets the macOS version, major version, and build with `sw_vers`

2. **Find the Latest Release**
   - Uses `jq` to find the `OSVersions` entry for the major version
   - Pulls its latest version, all valid builds (`AllBuilds`), and release date

3. **Check if Current**
   - Returns `0` if the build is in `AllBuilds`, or if the version is newer than the latest release

4. **Calculate Days**
   - Returns the days between the latest release date and today
   - Returns `999` if anything along the way fails

**API Scripts**

1. **Pre-flight**
   - Checks for the Jamf Pro URL, username, and password
   - Downloads the SOFA feed and gets a bearer token

2. **Get Computers**
   - Pages through Jamf Pro inventory 500 computers at a time

3. **Update the EA**
   - Runs the same lookup as its matching EA for each computer
   - Writes the result with a `PATCH` and logs each computer's result
   - Maximum OS Days Since Release API refreshes its token every 20 minutes

4. **Exit**
   - Invalidates the token and logs how many computers were updated, skipped, or failed

---

## Usage

**Extension attributes:**

- Deployed as Jamf extension attributes (Input Type: Script)
- Run as `root` during inventory updates
- Scoped to all managed Mac computers
- Require macOS 15 or later (`jq` is built in)
- Smart groups should match the Maximum OS EA with **like** on the OS name (e.g. `like Golden Gate`)

**API scripts:**

- Run manually with `zsh`, not `bash`, or as a Jamf policy
- **Before running, temporarily change the target EA's Input Type from Script to Text Field.** The Jamf Pro API can't write to Script EAs and returns `The value can't be modified for attribute with id`. Change it back to Script when the run is done.

| Script | Target EA |
|--------|-----------|
| Maximum OS EA API Population.zsh | 37 |
| Maximum OS Days Since Release API.zsh | 197 |

**Parameters (API scripts):**

| Parameter | Variable | Description | Default |
|-----------|----------|-------------|---------|
| 4 | `jamf_url` | Jamf Pro URL | None |
| 5 | `api_user` | API username | None |
| 6 | `api_pass` | API password | None |

---

## Notes for Developers

- Replaces `Get-LatestOSSupported.sh`, originally written by Zack Thompson and last updated by Mike Fredette (@beatlemike)
- Unlike the old script, there are no per-OS regex strings to update; new macOS releases are picked up from SOFA automatically
- RAM, storage, and OS-limitation checks from the old script were intentionally dropped
- `SupportedModels` entries are objects with the model identifiers under `Identifiers`, so the lookup matches against the whole entry as a string, with quotes around the model to avoid partial matches (e.g. `Mac14,1` vs `Mac14,12`)
- Days Since Release checks the build against `AllBuilds`, not just `Latest.Build`, since Apple ships more than one valid build per release (e.g. `26B131` and `26B8132` are both 27.2.1)
- The Maximum OS EA returns blank only if SOFA can't be reached and nothing has been saved yet
- EA writes use the v4 `computers-inventory-detail` endpoint; the v1 endpoint returns 400 errors
- Maximum OS EA API Population doesn't refresh its token, so a very long run could start failing with 401 errors

[platform-Jamf-shield]: https://img.shields.io/badge/platform-Jamf-blue
[language-zshell-shield]: https://img.shields.io/badge/language-zshell-green
[api-Jamf_Pro-shield]: https://img.shields.io/badge/api-Jamf_Pro-purple