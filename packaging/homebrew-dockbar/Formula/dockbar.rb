class Dockbar < Formula
  desc "Windows-style taskbar for macOS: yellow button hides windows, custom bar replaces the Dock"
  homepage "https://github.com/CraftyGameware/dockbar"
  url "https://github.com/CraftyGameware/dockbar/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "5665ef03d276ba1dc479561ff597ffd1997f45cea2d8625564e8c300815bf7e9"
  license "MIT"

  depends_on :macos

  def install
    sources = Dir["Sources/dockbar/*.swift"]
    system "swiftc", "-O", "-swift-version", "5", "-o", "dockbar", *sources
    system "codesign", "--force", "--sign", "-", "--identifier", "dev.dockbar", "dockbar"
    bin.install "dockbar"
  end

  def caveats
    <<~EOS
      Start dockbar (and have it start at every login):
        dockbar install --hide-dock     # leave off --hide-dock to keep the Dock visible

      Then add #{opt_bin}/dockbar to both lists in
      System Settings > Privacy & Security:
        - Accessibility ("Device Control and Data Access" on macOS 27 betas)
        - Screen & System Audio Recording

      After `brew upgrade dockbar`, run `dockbar install` again and re-add the permissions.
      Before `brew uninstall dockbar`, run `dockbar uninstall` to restore your Dock settings.
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/dockbar --version")
  end
end
