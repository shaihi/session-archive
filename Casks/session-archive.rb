cask "session-archive" do
  version "1.3.0"
  sha256 "007fdff8177a7d29fcd7a328ed8b0193d393ce57a879eb884a331dd489f91cf8"

  url "https://github.com/shaihi/session-archive/releases/download/v#{version}/Session-Archive-#{version}.dmg"
  name "Session Archive"
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"

  auto_updates true
  depends_on macos: :sequoia

  app "Session Archive.app"

  caveats <<~EOS
    The app is not notarized by Apple. The first time you open it, go to
    System Settings > Privacy & Security and choose Open Anyway.

    The command line tool is separate:
      brew install --formula shaihi/session-archive/session-archive
  EOS
end
