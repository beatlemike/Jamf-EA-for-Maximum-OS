#!/bin/zsh --no-rcs

####################################################################################################
#
# Maximum OS Days Since Release EA API Population
#
####################################################################################################
#
# Description
#
#   Pulls every computer's OS version and build from Jamf Pro, compares it to the MacAdmins SOFA
#   feed, and writes Days Since Release to a Text Field extension attribute for each computer.
#   Returns 0 if on the latest build or a newer version than production (betas), 999 on failure.
#
#   Parameter 4: Jamf Pro URL (e.g. https://example.jamfcloud.com)
#   Parameter 5: API Username
#   Parameter 6: API Password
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

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Jamf Pro
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

jamf_url="${4%/}"
api_user="$5"
api_pass="$6"
ea_id="197"
page_size="500"

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# SOFA
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

online_json_url="https://sofa.macadmins.io/v2/macos_data_feed.json"

# Load zsh's built-in version compare function
autoload -Uz is-at-least

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# User
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logged_in_user=$(/usr/bin/stat -f %Su /dev/console)
user_home=$(/usr/bin/dscl . -read "/Users/$logged_in_user" NFSHomeDirectory | /usr/bin/awk '{print $2}')

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Logging
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

log_dir="$user_home/Library/Logs/ORG"
log_name="SOFA Days Since Release API $(/bin/date "+%Y-%m-%d %H.%M.%S").log"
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

# Gets a bearer token and records when it was issued
getToken() {
	api_token=$(/usr/bin/curl -s -u "$api_user:$api_pass" -X POST "$jamf_url/api/v1/auth/token" | /usr/bin/jq -r '.token // empty')
	token_epoch=$(/bin/date "+%s")
}

# Gets a new token if the current one is older than 20 minutes
checkToken() {
	if (( $(/bin/date "+%s") - token_epoch > 1200 )); then
		logMe "Token older than 20 minutes, getting a new one"
		getToken
	fi
}

# Invalidates the bearer token
invalidateToken() {
	/usr/bin/curl -s -o /dev/null -H "Authorization: Bearer $api_token" -X POST "$jamf_url/api/v1/auth/invalidate-token"
}

# Writes a value to the EA for one computer and returns the HTTP code
writeEA() {
	local computer_id="$1"
	local ea_value="$2"

	/usr/bin/curl -s -o /dev/null -w "%{http_code}" \
		-H "Authorization: Bearer $api_token" \
		-H "Content-Type: application/json" \
		-X PATCH "$jamf_url/api/v4/computers-inventory-detail/$computer_id" \
		-d "{\"extensionAttributes\":[{\"definitionId\":\"$ea_id\",\"values\":[\"$ea_value\"]}]}"
}

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Days Since Release
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

# Returns days since the latest release for a computer's OS version and build
getDaysSinceRelease() {
	local system_version="$1"
	local system_build="$2"
	local system_major sofa_metadata latest_version latest_builds release_date_str release_epoch diff_days

	if [[ -z "$system_version" || "$system_version" == "null" ]]; then
		echo "999"
		return
	fi

	system_major=$(echo "$system_version" | /usr/bin/awk -F. '{print $1}')

	sofa_metadata=$(echo "$sofa_json" | /usr/bin/jq -r --arg major "$system_major" '
		.OSVersions[]
		| select(.OSVersion | contains($major))
		| "\(.Latest.ProductVersion)|\(.Latest.AllBuilds // [.Latest.Build] | join(","))|\(.Latest.ReleaseDate)"
	' 2>/dev/null)

	if [[ -z "$sofa_metadata" ]]; then
		echo "999"
		return
	fi

	latest_version=$(echo "$sofa_metadata" | /usr/bin/awk -F'|' '{print $1}')
	latest_builds=$(echo "$sofa_metadata" | /usr/bin/awk -F'|' '{print $2}')
	release_date_str=$(echo "$sofa_metadata" | /usr/bin/awk -F'|' '{print $3}')

	if [[ ",$latest_builds," == *",$system_build,"* ]]; then
		echo "0"
		return
	fi

	if [[ "$system_version" != "$latest_version" ]] && is-at-least "$latest_version" "$system_version"; then
		echo "0"
		return
	fi

	release_epoch=$(/bin/date -j -u -f "%Y-%m-%dT%H:%M:%S" "${release_date_str%Z}" "+%s" 2>/dev/null)

	if [[ -z "$release_epoch" ]]; then
		echo "999"
		return
	fi

	diff_days=$(( ($(/bin/date "+%s") - release_epoch) / 86400 ))
	(( diff_days < 0 )) && diff_days=0
	echo "$diff_days"
}

####################################################################################################
#
# Do The Thing
#
####################################################################################################

/bin/mkdir -p "$log_dir"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Begin Log
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "================================================================" "banner"
logMe " SOFA Days Since Release API" "banner"
logMe "================================================================" "banner"
logMe ""

if [[ -z "$jamf_url" || -z "$api_user" || -z "$api_pass" ]]; then
	logMe "ERROR: Missing Jamf URL, username, or password in parameters 4-6"
	exit 1
fi
logMe "Jamf Pro URL: $jamf_url"
logMe "EA ID: $ea_id"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# SOFA Feed
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Download SOFA Feed" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

sofa_json=$(/usr/bin/curl -sL "$online_json_url")

if ! echo "$sofa_json" | /usr/bin/jq -e '.OSVersions' >/dev/null 2>&1; then
	logMe "ERROR: Couldn't download or read the SOFA feed"
	exit 1
fi
logMe "SOFA feed downloaded"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Authenticate
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Authenticate" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

getToken

if [[ -z "$api_token" ]]; then
	logMe "ERROR: Couldn't get a bearer token, check URL and credentials"
	exit 1
fi
logMe "Bearer token received"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Get Computers
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Get Computers" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

computer_list=""
page=0

while true; do
	page_json=$(/usr/bin/curl -s -H "Authorization: Bearer $api_token" \
		"$jamf_url/api/v1/computers-inventory?section=GENERAL&section=OPERATING_SYSTEM&page=$page&page-size=$page_size&sort=id%3Aasc")

	page_count=$(echo "$page_json" | /usr/bin/jq '.results | length' 2>/dev/null)
	[[ -z "$page_count" || "$page_count" -eq 0 ]] && break

	computer_list+=$(echo "$page_json" | /usr/bin/jq -r '.results[] | "\(.id)|\(.general.name)|\(.operatingSystem.version)|\(.operatingSystem.build)"')
	computer_list+=$'\n'

	logMe "Got page $page ($page_count computers)"
	(( page++ ))
done

total_computers=$(echo "$computer_list" | /usr/bin/grep -c '|')

if (( total_computers == 0 )); then
	logMe "ERROR: No computers returned from Jamf Pro"
	invalidateToken
	exit 1
fi
logMe "Total computers: $total_computers"
logMe ""

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Update EA
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

logMe "----------------------------------------------------------------" "banner"
logMe " Update EA $ea_id" "banner"
logMe "----------------------------------------------------------------" "banner"
logMe ""

updated_count=0
failed_count=0

while IFS='|' read -r computer_id computer_name os_version os_build; do
	[[ -z "$computer_id" ]] && continue

	checkToken

	days_since=$(getDaysSinceRelease "$os_version" "$os_build")
	http_code=$(writeEA "$computer_id" "$days_since")

	if [[ "$http_code" == "200" || "$http_code" == "204" ]]; then
		logMe "$computer_name (ID $computer_id): macOS $os_version ($os_build) = $days_since days"
		(( updated_count++ ))
	else
		logMe "FAILED $computer_name (ID $computer_id): HTTP $http_code"
		(( failed_count++ ))
	fi
done <<< "$computer_list"

logMe ""
logMe "Updated: $updated_count"
logMe "Failed: $failed_count"
logMe ""

invalidateToken
logMe "Bearer token invalidated"
logMe ""

####################################################################################################
#
# Exit
#
####################################################################################################

logMe "================================================================" "banner"
logMe " Finished SOFA Days Since Release API" "banner"
logMe "================================================================" "banner"
exit 0