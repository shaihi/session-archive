class SessionArchive < Formula
  desc "Moves Claude Code conversations to iCloud Drive or OneDrive and back"
  homepage "https://github.com/shaihi/session-archive"
  url "https://github.com/shaihi/session-archive/releases/download/v1.2.0/Session-Archive-1.2.0-CLI.zip"
  sha256 "5a6c1ff9fedf285140579c7a4fd937d7af22f64a26fe28363df2bc65d06b8c1d"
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
