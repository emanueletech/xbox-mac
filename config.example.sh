# xbox-mac settings. Copy to ~/.config/xbox-mac/config.sh and edit.

# Live ID of your Xbox: needed to turn it on. With the console on, run `monitor.sh find`
# (or look in Settings > Devices & connections > Remote features on the console).
XBOX_ID=

# IP address of the Xbox. Optional: the console is also reached by broadcast.
XBOX_IP=

# Monitor inputs, as DDC values of VCP 60: 17 = HDMI 1, 18 = HDMI 2, 15 = DisplayPort, 16 = USB-C.
# If the Xbox half stays black, try the other HDMI value: some units number the two ports the other way round.
XBOX_INPUT=17
MAC_INPUT=16

# 0 = do not check that the console is on before showing it (for a console the Mac cannot see on the network).
XBOX_CHECK=1
