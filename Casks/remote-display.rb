# Homebrew cask for Remote Display.
#
#   brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
#   brew install --cask remote-display
#
# `version` and `sha256` are updated by scripts/prepare-release.sh.
cask "remote-display" do
  version "0.4.0"
  sha256 "108b997a1010d3020ca62305fbf249725d18d0303236cbf9e4c4665a4135b9dd"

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
