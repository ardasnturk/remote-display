# Homebrew cask for Remote Display.
#
#   brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
#   brew install --cask remote-display
#
# `version` and `sha256` are updated by scripts/prepare-release.sh.
cask "remote-display" do
  version "0.1.2"
  sha256 "eecb1805cf07eb8a46c5f14c96ddc5b262aa5a478305cde3df9da46410da2b43"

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
