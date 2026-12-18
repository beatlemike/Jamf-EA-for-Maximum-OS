#!/bin/zsh --no-rcs

####################################################################################################
#
# Maximum OS Days Since Release EA
#
####################################################################################################
#
# Description
#
#   Script to fetch Days Since Release from the MacAdmins SOFA Feed.
#   Returns 0 if on the latest build or a newer version than production (betas).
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
# SOFA 
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

online_json_url="https://sofa.macadmins.io/v2/macos_data_feed.json"
json_cache_dir="/private/var/tmp/sofa"
json_cache="$json_cache_dir/macos_data_feed.json"

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# System Details
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

system_version=$(/usr/bin/sw_vers -productVersion)
system_major=$(echo "$system_version" | /usr/bin/awk -F. '{print $1}')
system_build=$(/usr/bin/sw_vers -buildVersion)

# Load zsh's built-in version compare function
autoload -Uz is-at-least

####################################################################################################
#
# Do The Thing
#
####################################################################################################

/bin/mkdir -p "$json_cache_dir"
/usr/bin/curl -sL -o "$json_cache" "$online_json_url"

if [[ ! -f "$json_cache" ]]; then
	echo "<result>999</result>"
	exit 0
fi

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Pull the latest version, build, and release date for your OS branch
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

sofa_metadata=$(/usr/bin/jq -r --arg major "$system_major" '
	.OSVersions[]
	| select(.OSVersion | contains($major))
	| "\(.Latest.ProductVersion)|\(.Latest.AllBuilds // [.Latest.Build] | join(","))|\(.Latest.ReleaseDate)"
' "$json_cache" 2>/dev/null)

if [[ -z "$sofa_metadata" ]]; then
	echo "<result>999</result>"
	exit 0
fi

latest_version=$(echo "$sofa_metadata" | /usr/bin/awk -F'|' '{print $1}')
latest_builds=$(echo "$sofa_metadata" | /usr/bin/awk -F'|' '{print $2}')
release_date_str=$(echo "$sofa_metadata" | /usr/bin/awk -F'|' '{print $3}')

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Return 0 days if on the latest build, or on a newer version than production (betas)
# Same version but different build (e.g. 27.2 beta after 27.2 release) counts as behind
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ ",$latest_builds," == *",$system_build,"* ]]; then
	echo "<result>0</result>"
	exit 0
fi

if [[ "$system_version" != "$latest_version" ]] && is-at-least "$latest_version" "$system_version"; then
	echo "<result>0</result>"
	exit 0
fi

# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #
# Calculate days since the latest release
# # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # # #

if [[ -n "$release_date_str" ]]; then
	# Strip the trailing Zulu timezone token and parse as UTC
	clean_date=$(echo "$release_date_str" | /usr/bin/sed 's/Z$//')
	
	release_epoch=$(/bin/date -j -u -f "%Y-%m-%dT%H:%M:%S" "$clean_date" "+%s" 2>/dev/null)
	current_epoch=$(/bin/date "+%s")
	
	if [[ -n "$release_epoch" ]]; then
		diff_days=$(( (current_epoch - release_epoch) / 86400 ))
		(( diff_days < 0 )) && diff_days=0
		echo "<result>$diff_days</result>"
	else
		echo "<result>999</result>"
	fi
else
	echo "<result>999</result>"
fi

####################################################################################################
#
# Exit
#
####################################################################################################

exit 0