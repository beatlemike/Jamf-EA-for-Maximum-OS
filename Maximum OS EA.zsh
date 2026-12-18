#!/bin/zsh --no-rcs

####################################################################################################
#
# Maximum OS Extension Attribute
#
####################################################################################################
#
# Description
#
#   Checks the SOFA feed and returns the name of the newest macOS this Mac supports.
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

sofa_json=$(/usr/bin/curl -sfL "https://sofa.macadmins.io/v2/macos_data_feed.json")
model_id=$(/usr/sbin/sysctl -n hw.model)
max_os_file="/Library/Application Support/JAMF/ORG/MaxOS/Inventory.plist"

####################################################################################################
#
# Functions
#
####################################################################################################

# Walks SOFA versions newest to oldest and returns the first name that supports this model
getMaxSofaName() {
    max_name=$(echo "$sofa_json" | /usr/bin/jq -r --arg model "$model_id" 'first(.OSVersions[] | select(.SupportedModels | tostring | contains("\"" + $model + "\""))) | (.OSVersion | split(" ")) as $os | "\($os[-1]) \($os[:-1] | join(" ")) (\(.Latest.ProductVersion))"' 2>/dev/null)
}

####################################################################################################
#
# Main
#
####################################################################################################

getMaxSofaName

if [[ -n "$max_name" ]]; then
    /bin/mkdir -p "$(/usr/bin/dirname "$max_os_file")"
    /usr/bin/defaults write "$max_os_file" latest_os_supported "$max_name"
    /usr/sbin/chown root:wheel "$max_os_file"
    /bin/chmod 644 "$max_os_file"
else
    max_name=$(/usr/bin/defaults read "$max_os_file" latest_os_supported 2>/dev/null)
fi

####################################################################################################
#
# Exit
#
####################################################################################################

echo "<result>$max_name</result>"