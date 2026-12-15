{
  # Set up extra flags on vivaldi
  home.file.".local/share/applications/vivaldi-stable.desktop".text = ''
    [Desktop Entry]
    Version=1.0
    Name=Vivaldi
    Exec=vivaldi --password-store=kwallet6 --disable-features=DbusSecretPortal --force-dark-mode --ozone-platform=x11 %U
    StartupNotify=true
    Terminal=false
    Icon=vivaldi
    Type=Application
    Categories=Network;WebBrowser;
    MimeType=application/pdf;application/rdf+xml;application/rss+xml;application/xhtml+xml;application/xhtml_xml;application/xml;image/gif;image/jpeg;image/png;image/webp;text/html;text/xml;x-scheme-handler/ftp;x-scheme-handler/http;x-scheme-handler/https;x-scheme-handler/mailto;text/markdown;
    Actions=new-window;new-private-window;

    [Desktop Action new-window]
    Name=New Window
    Exec=vivaldi --password-store=kwallet6 --disable-features=DbusSecretPortal --force-dark-mode --ozone-platform=x11 --new-window

    [Desktop Action new-private-window]
    Name=New Private Window
    Exec=vivaldi --password-store=kwallet6 --disable-features=DbusSecretPortal --force-dark-mode --ozone-platform=x11 --incognito
  '';
}
