cask "winmouse" do
  version "0.3.3"
  sha256 "623ff5dc5151292625db614ede3555db8d808695797a1af1d5bb97ad97549905"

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
