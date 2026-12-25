#!/bin/sh
# The default sink's node, as JSON, so the lyrics widget can read the latency PipeWire publishes for
# it: an A2DP headset reports ~200 ms there and a USB DAC a few tens, which is exactly the delay the
# words have to be shown ahead of the player's clock.
#
#   output-latency.sh   ->  pw-dump of that node (parsed by LyricsMath.sinkLatencyMs)
#
# Prints nothing when there is no sink to ask (no wireplumber, no audio): the caller keeps its own
# fallback rather than being told "zero".
id=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | head -1 | tr -dc '0-9')
[ -n "$id" ] || exit 0
exec pw-dump "$id" 2>/dev/null
