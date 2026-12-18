#!/bin/zsh --no-rcs

####################################################################################################
#
# Maximum OS EA API Population
#
####################################################################################################
#
# Description
#
#   Pulls every computer's Model Identifier from Jamf Pro, checks the SOFA feed for the newest
#   macOS each model supports, and writes that name to extension attribute 37.
#
#   Parameter 4: Jamf Pro URL (e.g. https://yourinstance.jamfcloud.com)
#   Parameter 5: API username
#   Parameter 6: API password
#
####################################################################################################
#
# HISTORY
#
#   Version 1.0.0, 12.17.2026, Mike Fredette (@beatlemike)
#
####################################################################################################

####################################################################################################
#
# Global Variables
#
####################################################################################################

jamf_url="${4%/}"
api_user="$5"
api_pass="$6"
ea_id="37"

sofa_url="https://sofa.macadmins.io/v2/macos_data_feed.json"

current_user=$(/usr/bin/stat -f%Su /dev/console)
user_home=$(/usr/bin/dscl . read "/Users/$current_user" NFSHomeDirectory | /usr/bin/awk '{print $2}')

log_dir="$user_home/Library/Logs/ORG"
log_name="SOFA_Based_Maximum_OS_EA_Population $(/bin/date "+%Y-%m-%d %H.%M.%S").log"
logfile="$log_dir/$log_name"

####################################################################################################
#
# Functions
#
####################################################################################################

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Logs a timestamped message to terminal
logMe() {
  local msg="$1"
  local notimestamp="$2"

  if [[ -z "$msg" || -n "$notimestamp" ]]; then
    echo "$msg"
    [[ -n "$logfile" ]] && echo "$msg" >> "$logfile"
    return
  fi

  local ts
  ts=$(date "+%b %e %T")

  echo "$ts $msg"
  [[ -n "$logfile" ]] && echo "$ts $msg" >> "$logfile"
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Pro API
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Gets a bearer token using the API username and password
getToken() {
    token=$(/usr/bin/curl -s -u "$api_user:$api_pass" -X POST "$jamf_url/api/v1/auth/token" | /usr/bin/jq -r '.token // empty')
}

# Invalidates the bearer token when we're done
invalidateToken() {
    /usr/bin/curl -s -o /dev/null -H "Authorization: Bearer $token" -X POST "$jamf_url/api/v1/auth/invalidate-token"
}

# Gets one page of computers with their ID and Model Identifier
getComputerPage() {
    /usr/bin/curl -s -H "Authorization: Bearer $token" -H "Accept: application/json" \
        "$jamf_url/api/v4/computers-inventory?section=HARDWARE&page=$1&page-size=500" \
        | /usr/bin/jq -r '.results[]? | "\(.id) \(.hardware.modelIdentifier // "")"'
}

# Writes the maximum OS name to the extension attribute for one computer
updateEA() {
    /usr/bin/curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $token" \
        -H "Content-Type: application/json" -X PATCH \
        "$jamf_url/api/v4/computers-inventory-detail/$1" \
        -d "{\"extensionAttributes\":[{\"definitionId\":\"$ea_id\",\"values\":[\"$2\"]}]}"
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# SOFA
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Returns the newest macOS name in SOFA that supports the given model
getMaxSofaName() {
    echo "$sofa_json" | /usr/bin/jq -r --arg m "$1" \
        'first(.OSVersions[] | select(.SupportedModels | tostring | contains("\"" + $m + "\""))) | (.OSVersion | split(" ")) as $os | "\($os[-1]) \($os[:-1] | join(" ")) (\(.Latest.ProductVersion))"'
}

####################################################################################################
#
# Do The Thing
#
####################################################################################################

/bin/mkdir -p "$log_dir"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pre-flight
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "================================================================" "banner"
logMe " SOFA Based Maximum OS EA Population" "banner"
logMe "================================================================" "banner"
logMe ""

if [[ -z "$jamf_url" || -z "$api_user" || -z "$api_pass" ]]; then
    logMe "ERROR: Missing Jamf URL, username, or password (parameters 4-6). Aborting."
    exit 1
fi

sofa_json=$(/usr/bin/curl -sfL "$sofa_url")
if [[ -z "$sofa_json" ]]; then
    logMe "ERROR: Could not download the SOFA feed. Aborting."
    exit 1
fi
logMe "SOFA feed downloaded"

getToken
if [[ -z "$token" ]]; then
    logMe "ERROR: Could not authenticate with Jamf Pro. Aborting."
    exit 1
fi
logMe "Authenticated as: $api_user"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Inventory
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Get Inventory Count" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

page=0
computers=""
while true; do
    page_results=$(getComputerPage "$page")
    [[ -z "$page_results" ]] && break
    computers+="$page_results"$'\n'
    page=$((page + 1))
done

total_count=$(echo "$computers" | /usr/bin/grep -c .)
logMe "Total computers to check: $total_count"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Update Computers
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Updating Maximum OS EAs" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

checked_count=0
updated_count=0
skipped_count=0
failed_count=0

while read -r computer_id model_id; do
    [[ -z "$computer_id" ]] && continue
    checked_count=$((checked_count + 1))

    logMe "[$checked_count/$total_count]"
    logMe "  Checking: ID $computer_id (${model_id:-No Model})"

    if [[ -z "$model_id" ]]; then
        logMe "  SKIPPED: No Model Identifier"
        skipped_count=$((skipped_count + 1))
        continue
    fi

    max_name=$(getMaxSofaName "$model_id")
    if [[ -z "$max_name" ]]; then
        logMe "  SKIPPED: $model_id not found in SOFA"
        skipped_count=$((skipped_count + 1))
        continue
    fi

    result=$(updateEA "$computer_id" "$max_name")
    if [[ "$result" == "200" || "$result" == "204" ]]; then
        logMe "  Computer Updated: $max_name"
        updated_count=$((updated_count + 1))
    else
        logMe "  WARNING: Update failed — HTTP $result"
        failed_count=$((failed_count + 1))
    fi
done <<< "$computers"

invalidateToken
logMe ""

####################################################################################################
#
# Exit
#
####################################################################################################

logMe "================================================================" "banner"
logMe " SOFA Based Maximum OS EAs Populated" "banner"
logMe "================================================================" "banner"
logMe "Updated: $updated_count" "banner"
logMe "Skipped: $skipped_count" "banner"
logMe "Failed:  $failed_count" "banner"
logMe ""
exit 0