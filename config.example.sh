# xbox-mac settings. Copy to ~/.config/xbox-mac/config.sh and edit.

# Live ID of your Xbox: needed to turn it on and off. With the console on, run `monitor.sh find`.
XBOX_ID=

# Turning the Xbox on and off goes through Xbox Live and needs the client ID of an app registered
# with Microsoft (see the README), plus a sign-in from the app. Leave empty to do without.
XBL_CLIENT_ID=
# XBL_CLIENT_SECRET=                                     # only if your app registration has one
# XBL_REDIRECT=http://localhost:8888/auth/callback       # must match the app registration

# IP address of the Xbox. Optional: the console is also reached by broadcast.
XBOX_IP=

# Monitor inputs, as DDC values of VCP 60: 17 = HDMI 1, 18 = HDMI 2, 15 = DisplayPort, 16 = USB-C.
# If the Xbox half stays black, try the other HDMI value: some units number the two ports the other way round.
XBOX_INPUT=17
MAC_INPUT=16

# Look of the window: glass (default) or sunset (evening sky, palm trees, neon colours).
THEME=glass
# A picture of your own behind the window (any image file), instead of the drawn backdrop.
BACKGROUND=

# 0 = do not check that the console is on before showing it (for a console the Mac cannot see on the network).
XBOX_CHECK=1
