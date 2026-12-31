cask "winmouse" do
  version "1.0.0"
  sha256 "c7d0182fda69595a9cd4f023bc8bc5dbc596a811c2e6ccf4ed5ee142e53f31b1"

  url "https://github.com/anilmetin0/winmouse/releases/download/v#{version}/WinMouse-#{version}.dmg"
  name "WinMouse"
  desc "Windows pointer acceleration and wheel scrolling for external mice"
  homepage "https://anilmetin0.github.io/winmouse/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "WinMouse.app"

  uninstall quit: "io.github.anilmetin0.winmouse"

  caveats <<~EOS
    Wheel scrolling and side buttons need a permission in Privacy & Security:
    System & App Protection Override on macOS 27.3 and later (choose Override
    System Protections), Accessibility on macOS 26 and earlier.
    If those stop working after updating from 0.3.3 or earlier, remove WinMouse from that list and
    add /Applications/WinMouse.app again.
  EOS
end
