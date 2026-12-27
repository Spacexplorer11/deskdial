class Deskdial < Formula
  desc "Menu bar volume and brightness for monitors macOS can't adjust"
  homepage "https://github.com/Spacexplorer11/deskdial"
  url "https://github.com/Spacexplorer11/deskdial.git", tag: "v0.1", revision: "a760fce06c2b289da3040ac4d83e4da80421aeb1"
  license "MIT"

  depends_on xcode: ["27.0", :build]
  depends_on arch: :arm64
  depends_on macos: :golden_gate

  def install
    # Swift's own sandbox can't run inside Homebrew's.
    ENV["SWIFT_FLAGS"] = "-disable-sandbox"
    system "./build.sh"
    prefix.install "build/DeskDial.app"
  end

  def caveats
    <<~EOS
      To put DeskDial in Applications (repeat this after an upgrade):
        rm -rf /Applications/DeskDial.app
        cp -R #{opt_prefix}/DeskDial.app /Applications/
        open /Applications/DeskDial.app

      Before you uninstall, turn off "Open at login" and quit DeskDial, then
      delete /Applications/DeskDial.app.
    EOS
  end

  test do
    system "codesign", "--verify", "--strict", prefix/"DeskDial.app"
  end
end
