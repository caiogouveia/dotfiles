#!/usr/bin/env bash
pid=$(pgrep gammastep)
if [[ $1 = "toggle" ]]; then
	if pgrep -x "gammastep" > /dev/null; then
		kill -9 $(pgrep -x "gammastep");
	else
		# gammastep -O ${GAMMASTEP_NIGHT:-3500} &
		gammastep -c $HOME/.config/gammastep/config.ini -m wayland &
	fi
fi

if pgrep -x "gammastep" > /dev/null; then
	echo "<span font_family='JetBrainsMono Nerd Font' size='120%' rise='-1pt'></span>"
	echo "Nightlight is on"
else
	echo "<span font_family='JetBrainsMono Nerd Font' size='120%' rise='-1pt'></span>"
	echo "Nightlight is off"
fi
