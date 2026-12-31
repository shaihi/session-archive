class SessionArchive < Formula
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"
  url "https://github.com/shaihi/session-archive/releases/download/v1.3.0/Session-Archive-1.3.0-CLI.zip"
  sha256 "39c5d9cab216f8d7ddbb33295e90c9c7bdef41e006ad050fca04928acef9fb21"
  license "MIT"

  depends_on macos: :sequoia

  def install
    bin.install "session-archive"
    prefix.install Dir["LICENSE*"]
  end

  def caveats
    <<~EOS
      This is the command line tool. Start with: session-archive --help
      The app is separate:
        brew install --cask shaihi/session-archive/session-archive
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/session-archive --version")
  end
end
