class SessionArchive < Formula
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"
  url "https://github.com/shaihi/session-archive/releases/download/v1.1.0/Session-Archive-1.1.0.zip"
  sha256 "ad364cd5f4a31cc00641588a95511fa4a884042379eba330c0a528d5c0586ab3"
  license "MIT"

  depends_on macos: :sequoia

  def install
    # Homebrew unpacks the zip and enters its only folder, the app itself.
    (prefix/"Session Archive.app").install "Contents"
    bin.install_symlink prefix/"Session Archive.app/Contents/Helpers/session-archive"
  end

  def caveats
    <<~EOS
      Open the app with: session-archive
      Or stay in the terminal: session-archive --help
      To also see it in Applications:
        ln -sf "#{opt_prefix}/Session Archive.app" /Applications/
    EOS
  end

  test do
    system "/usr/bin/codesign", "--verify", "--strict", prefix/"Session Archive.app"
    assert_match version.to_s, shell_output("#{bin}/session-archive --version")
  end
end
