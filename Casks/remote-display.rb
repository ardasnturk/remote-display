# Homebrew cask for Remote Display.
#
#   brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
#   brew install --cask remote-display
#
# `version` and `sha256` are updated by scripts/prepare-release.sh.
cask "remote-display" do
  version "0.5.0"
  sha256 "a9d322749761b41c33c368eed7707df8525d7a69bf58a7b095a753e92b2a8fb1"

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
