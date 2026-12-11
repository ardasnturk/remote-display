# Homebrew cask for Remote Display.
#
#   brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
#   brew install --cask remote-display
#
# `version` and `sha256` are updated by scripts/prepare-release.sh.
cask "remote-display" do
  version "0.1.3"
  sha256 "a96adbb77ebda1cc26bf70bcc40bebb868def33441677ba6bd25ce5aa3854ff2"

  url "https://github.com/ardasnturk/remote-display/releases/download/v#{version}/RemoteDisplay-#{version}.dmg"
  name "Remote Display"
  desc "Show and control your Mac's windows from an iPhone or iPad"
  homepage "https://remote-display.ardasnturk.com"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sequoia"

  app "Remote Display.app"

  uninstall quit:       "com.ardasenturk.RemoteDisplay.Mac",
            login_item: "Remote Display"

  zap trash: [
    "~/Library/Application Support/RemoteDisplay",
    "~/Library/Preferences/com.ardasenturk.RemoteDisplay.Mac.plist",
  ]
end
