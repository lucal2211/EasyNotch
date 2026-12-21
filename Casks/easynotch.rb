# Homebrew cask, updated by the release workflow.
#   brew tap lucal2211/easynotch https://github.com/lucal2211/EasyNotch
#   brew install --cask easynotch
cask "easynotch" do
  version "0.4"
  sha256 "291548357276c106734bf070fa8632889c2cad91f87e91bdb905ea82d6bad64b"

  url "https://github.com/lucal2211/EasyNotch/releases/download/v#{version}/EasyNotch-#{version}.dmg"
  name "EasyNotch"
  desc "Dynamic Island for the MacBook notch"
  homepage "https://github.com/lucal2211/EasyNotch"

  depends_on macos: ">= :tahoe"

  app "EasyNotch.app"

  # The app isn't notarized (no paid developer account), so macOS would block the first launch.
  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/EasyNotch.app"]
  end

  uninstall quit: "de.luca.easynotch"

  zap trash: [
    "~/Library/Application Support/EasyNotch",
    "~/Library/Preferences/de.luca.easynotch.plist",
  ]
end
