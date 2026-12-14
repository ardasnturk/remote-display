# Homebrew cask for Remote Display.
#
#   brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
#   brew install --cask remote-display
#
# `version` and `sha256` are updated by scripts/prepare-release.sh.
cask "remote-display" do
  version "0.1.7"
  sha256 "a8457b5b39ac65c817c887abdd474b38efb31a7721ada8e59977175ef0103ced"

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
