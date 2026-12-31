// Engine_Householder
// a bucket-brigade feedback delay network reverb: three modulated, band-limited delay lines,
// after the analogue topology of a BBD reverb pedal, doubled for stereo (one room per side,
// cross-fed). One side:
//
//   in -> input stage -+-> (+) -> BBD 1 -+-> y1 ------------------------------+
//                      +-> (+) -> BBD 2 -+-> y2 -------------------------+    |
//                      +-> (+) -> BBD 3 -+-> y3 ---------------------+   |    |
//                           ^  ^         |                           v   v    v
//                           |  +-- -g ---+ (each line's own VCA, out of phase)
//                           +-- +g ---- tilt(y1 + y2 + y3) <--------(sum)  (the fourth path, in phase)
//                                         |
//                                         +-> hi cut -> mix -> volume -> out
//
// The own path (-g) and the shared path (+g) cancel each line's feedback to itself, so each line
// is fed only by the other two: the Householder-like matrix g * (J - I). The TONE tilt filter sits
// in the shared path only, so the cancellation is never exact. That's the character.
//
// commands (all smoothed in the synth):
//   size f      reference delay in seconds (0.0015..0.15): line 1; lines 2 and 3 follow RATIO
//   ratio f     0..1; 0.5 = all three lines equal, CW lengthens lines 2/3, CCW shortens them
//   decay f     0..1: gain of all four feedback paths (single reflection .. self-oscillation)
//   tone f      0..1: tilt filter around 500 Hz; 0.5 flat, CW brighter, CCW darker
//   mix f       0 = dry, 1 = wet; equal-power crossfade
//   volume f    linear output gain (0..4)
//   depth i     modulation depth: 0 none, 1 slight, 2 more
//   modtype i   modulation type: 0 cyclical, 1 both, 2 random
//   hicut f     first-order low pass on the wet output, Hz (8000 open, 4000 slight, 2000 more)
//   input f     input stage gain in dB (-24..+24), soft-saturating
//   noise f     BBD hiss amount 0..1 (inside the loop: it builds with DECAY)
//   field i     0 = mono (L+R summed in, mono out, like the pedal)
//               1 = stereo (L and R each into their own room, dry kept L/R)
//               2 = mono > stereo (L+R into both rooms, stereo out: one guitar, wide room)
//   width f     0..1: how much longer the right room's lines are (up to 30%, at least 3 ms): spread
//   bypass i    0/1: input to the room muted, dry passes; the room rings out (trails)
//   trails i    0/1: 1 = the tail rings on in bypass, 0 = the wet is muted too
//
//   send_a f    level 0..1 to the fx mod's ~sendA bus (post-volume, includes bypass)
//   send_b f    level 0..1 to the fx mod's ~sendB bus
//
// polls: hh_line1, hh_line2, hh_line3 (each line's output level, 0..1),
//        hh_wet (wet output level, 0..1)

Engine_Householder : CroneEngine {
	var synth;
	var buses;
	var sinkBus; // owned fallback for the sends when the fx mod isn't there

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	// the three line lengths in seconds for a SIZE (s) and RATIO (0..1). Lua mirrors this in
	// lib/householder_engine.lua (Householder.delays) for the screen: keep them in step.
	*delays { arg size, ratio;
		var r = 2 ** ((ratio - 0.5) * 3); // 0.35 .. 2.83
		^[size, size * (r ** 0.618), size * r].clip(0.0015, 0.3)
	}

	// the room itself, shared by this engine and the fx mod effect (FxHouseholder).
	// Two networks, one per side (L and R), each the pedal's three lines; R's lines are a little
	// longer (WIDTH) and move on their own, and the shared paths cross-feed, so a source on one
	// side blooms into the other. It makes its own named controls (size, ratio, decay, tone,
	// volume, depth, modtype, hicut, input, noise, field, width); the caller gives the raw inputs
	// plus mix, bypass and the trails switch, already smoothed (or constants), and gets back
	// (out: stereo array, lines: [3 levels], wet: level).
	// ctl (optional) replaces any of those controls with a signal of the caller's, in engine units
	// (volume linear, size in s, hicut in Hz, input in dB): the fx rack sends param values raw.
	*room { arg rawL, rawR, mix = 1, bypass = 0, trails = 1, ctl;
		var c = ctl ? ();
		var size = c[\size] ?? { \size.kr(0.04) }, ratio = c[\ratio] ?? { \ratio.kr(0.5) };
		var decay = c[\decay] ?? { \decay.kr(0.55) }, tone = c[\tone] ?? { \tone.kr(0.5) };
		var volume = c[\volume] ?? { \volume.kr(1) }, depth = c[\depth] ?? { \depth.kr(1) };
		var modtype = c[\modtype] ?? { \modtype.kr(1) }, hicut = c[\hicut] ?? { \hicut.kr(8000) };
		var input = c[\input] ?? { \input.kr(0) }, noise = c[\noise] ?? { \noise.kr(0.2) };
		var field = c[\field] ?? { \field.kr(1) }, width = c[\width] ?? { \width.kr(0.5) };

		// field: 0 mono (sum in, mono out, like the pedal), 1 stereo (L/R kept), 2 mono > stereo
		// (sum into both rooms, stereo out). Lagged weights so switching doesn't click.
		var sep = BinaryOpUGen('==', field.round, 1).lag(0.05);   // inputs kept apart
		var mono = BinaryOpUGen('==', field.round, 0).lag(0.05);  // output folded to mono
		var sum = rawL + rawR;
		var drive = input.lag(0.05).dbamp;
		var stage = { arg x; (x * drive * 1.2).tanh / 1.2 };
		var dry = [(sum * (1 - sep)) + (rawL * sep), (sum * (1 - sep)) + (rawR * sep)];
		var feeds = dry.collect(stage) * (1 - bypass);

		// DECAY: gain of the four VCAs, as a curve. The loop's common mode gain is 2g, so g = 0.5 is
		// the edge, placed at 0.8 on the knob ("2-3 o'clock"); the rest of the knob sings. It rises
		// fast just past the edge: small rooms with spread lines or a TONE off noon lose more per
		// turn, and at 0.85 (3:30) the pedal sings there too
		var g = IEnvGen.kr(Env([0, 0.2, 0.4, 0.45, 0.48, 0.5, 0.575, 0.65], [0.25, 0.25, 0.15, 0.1, 0.05, 0.05, 0.15]),
			decay.lag(0.1).clip(0, 1));
		// TONE: a tilt around 500 Hz, flat at noon; each end cuts the far side by up to 4.5 dB. It
		// sits in the loop, so it shapes the decay per band; it never boosts, since any gain above
		// unity in the loop makes the room sing at moderate DECAY (the wet gets makeup below)
		var tiltA = (tone.lag(0.05).clip(0, 1) - 0.5) * 2;
		var highG = 2 ** (tiltA.min(0) * 0.75);
		var lowG = 2 ** (tiltA.neg.min(0) * 0.75);
		var tiltC = exp(-2pi * 500 * SampleDur.ir);
		var tilt = { arg x; var lp = OnePole.ar(x, tiltC); (lp * lowG) + ((x - lp) * highG) };
		var dtsA = this.delays(size.lag(0.3), ratio.lag(0.3));
		// R's lines are longer by width * 30%, but by at least width * 3 ms: the two rooms share
		// resonances only near 1 / offset, which is where the singing lands, so a purely relative
		// offset made tiny rooms sing at kHz (7 / SIZE)
		var wB = width.lag(0.3).clip(0, 1) * (1 - mono);
		var dtsB = dtsA.collect { arg d; d + (max(d * 0.3, 0.003) * wB) };
		var dts = dtsA ++ dtsB;

		// modulation from the "microcontroller": every line its own cyclical and random motion
		var depthAmt = Select.kr(depth.round.clip(0, 2), [0, 0.006, 0.025]).lag(0.2);
		var cycW = Select.kr(modtype.round.clip(0, 2), [1, 0.7, 0]).lag(0.2);
		var rndW = Select.kr(modtype.round.clip(0, 2), [0, 0.7, 1]).lag(0.2);
		var mods = [0.53, 0.71, 0.89, 0.61, 0.79, 0.97].collect { arg rate, i;
			(SinOsc.kr(rate, i * 1.1) * cycW) + (LFNoise2.kr(rate * 1.7 + 0.2) * rndW)
		};

		// the loop: LocalIn holds the six line outputs of the previous block; each line's delay is
		// shortened by one block so the loop time is the line's own length
		var fb = LocalIn.ar(6);
		// the cross-feed fades out as the room starts to sing (0.8 to 0.85): the two rooms' lengths
		// differ, so sharing cancels part of the loop, and most stereo rooms never sang at all
		var cross = 0.25 * (1 - mono) * IEnvGen.kr(Env([1, 1, 0, 0], [0.8, 0.05, 0.15]), decay.lag(0.1).clip(0, 1));
		// near the singing edge the shared path darkens (a driven BBD loses its top): the singing
		// settles on a low harmonic, a note, instead of screeching on whichever high one wins.
		// Below 0.7 it's out of the way (16 kHz), so the reverb itself is unchanged
		var damp = IEnvGen.kr(Env([16000, 16000, 4500, 2500], [0.7, 0.1, 0.2], \exp), decay.lag(0.1).clip(0, 1));
		var dampC = exp(-2pi * damp * SampleDur.ir);
		var sharedA = OnePole.ar(tilt.(fb[0..2].sum), dampC), sharedB = OnePole.ar(tilt.(fb[3..5].sum), dampC);
		var shared = [(sharedA * (1 - cross)) + (sharedB * cross), (sharedB * (1 - cross)) + (sharedA * cross)];
		// NOISE: squared up to the default (0.2), then steeper, to +25 dB at the top: the pedal's hiss
		var nz = noise.lag(0.1).clip(0, 1);
		var hiss = nz.squared * 0.004 * (1 + (((nz - 0.2).max(0) * 1.25).squared * 17));
		var ys = 6.collect { arg i;
			var side = (i / 3).floor;
			var dtA = Lag.ar(K2A.ar(dts[i] * (1 + (mods[i] * depthAmt))), 0.01);
			// a BBD's bandwidth follows its clock (4096 stages): the longer the line, the darker
			// (LPF reads its cutoff once per block, so a control-rate cutoff is the same sound, cheaper)
			var bw = ((1024 / A2K.kr(dtA)) * 0.7).clip(2000, 13000);
			// own path (-g, out of phase) + shared path (+g, in phase): the line hears the others
			var x = feeds[side] + (g * (shared[side] - fb[i]));
			// BBD headroom: the loop saturates instead of running away, and a loud input
			// can override the singing
			x = (x * 0.7).tanh / 0.7;
			x = DelayC.ar(LPF.ar(x, 13000), 0.35, (dtA - ControlDur.ir).max(0));
			x = LPF.ar(x, bw);
			LeakDC.ar(x + PinkNoise.ar(hiss))
		};
		var wet, levels, lvl, final, wetGain, dryGain;
		LocalOut.ar(ys);

		// the wet output: each room's tilted sum, then the first-order hi cut, then a soft ceiling
		// (linear at playing levels) so the singing stays below full scale
		wet = [tilt.(ys[0..2].sum), tilt.(ys[3..5].sum)] * (2 ** (tiltA.abs * 0.375));
		wet = (wet * (1 - (mono * 0.5))) + (wet.reverse * (mono * 0.5));
		wet = wet.collect { arg w;
			OnePole.ar(w, exp(-2pi * hicut.lag(0.05).clip(200, 20000) * SampleDur.ir))
		};
		wet = (wet * 0.4).tanh;

		// the readings only drive the screen: their followers run at control rate (one sample per
		// block, cheaper on the Pi), on the block's first sample. The audio doesn't use them
		levels = 3.collect { arg i; Amplitude.kr(A2K.kr((ys[i] + ys[i + 3]) * 0.5), 0.01, 0.25) };
		lvl = Amplitude.kr(A2K.kr((wet[0] + wet[1]) * 0.5), 0.01, 0.3);

		// bypass: the dry passes untouched (routed like the field); with trails the tail rings
		// on, without it the wet fades out with the dry
		// fully wet, no bypass (the fx mod's units): the dry term is dry * cos(pi/2) = dry * 6e-17
		if((mix == 1) and: { bypass == 0 }) {
			final = wet;
		} {
			dryGain = (mix * 0.5pi).cos;
			wetGain = (mix * 0.5pi).sin;
			final = (dry * (dryGain + ((1 - dryGain) * bypass)))
				+ (wet * wetGain * (1 - (bypass * (1 - trails))));
		};
		final = final * volume.lag(0.05);
		^(out: final, lines: levels, wet: lvl)
	}

	*synthDef {
		^SynthDef(\householder_room, {
			arg inL = 0, inR = 1, out = 0,
			busL1 = 0, busL2 = 1, busL3 = 2, busWet = 3,
			mix = 0.4, bypass = 0, trails = 1,
			sendABus = 0, sendBBus = 0, sendA = 0, sendB = 0;
			var r = this.room(In.ar(inL), In.ar(inR), mix.lag(0.05), bypass.lag(0.02), trails.lag(0.02));
			Out.kr(busL1, r[\lines][0]);
			Out.kr(busL2, r[\lines][1]);
			Out.kr(busL3, r[\lines][2]);
			Out.kr(busWet, r[\wet]);
			Out.ar(out, r[\out]);
			// the final output also feeds the fx mod sends (post-volume, like a pedal into the next one)
			Out.ar(sendABus, r[\out] * sendA.lag(0.05));
			Out.ar(sendBBus, r[\out] * sendB.lag(0.05));
		});
	}

	alloc {
		var sendBusA, sendBusB;
		buses = Array.fill(4, { Bus.control(context.server, 1) });
		// fx mod's global stereo send buses (sixolet/fx makes them at startup, the
		// sonocircuit fork at script_pre_init, before engine load)
		sendBusA = ~sendA;
		sendBusB = ~sendB;
		if(sendBusA.isNil or: { sendBusB.isNil }) {
			sinkBus = Bus.audio(context.server, 2);
			sendBusA = sendBusA ? sinkBus;
			sendBusB = sendBusB ? sinkBus;
			"Engine_Householder: fx mod send buses not found; sends are silent".postln;
		};
		this.class.synthDef.send(context.server);
		context.server.sync;

		synth = Synth.new(\householder_room, [
			\inL, context.in_b[0].index,
			\inR, context.in_b[1].index,
			\out, context.out_b.index,
			\busL1, buses[0].index,
			\busL2, buses[1].index,
			\busL3, buses[2].index,
			\busWet, buses[3].index,
			\sendABus, sendBusA.index,
			\sendBBus, sendBusB.index
		], context.xg);

		[
			[\size, 0.0015, 0.15], [\ratio, 0, 1], [\decay, 0, 1], [\tone, 0, 1],
			[\mix, 0, 1], [\volume, 0, 4], [\hicut, 200, 20000], [\input, -24, 24],
			[\noise, 0, 1], [\width, 0, 1]
		].do { arg spec;
			var name = spec[0], lo = spec[1], hi = spec[2];
			this.addCommand(name, "f", { arg msg; synth.set(name, msg[1].clip(lo, hi)) });
		};
		[[\depth, 2], [\modtype, 2], [\field, 2], [\bypass, 1], [\trails, 1]].do { arg spec;
			var name = spec[0], hi = spec[1];
			this.addCommand(name, "i", { arg msg; synth.set(name, msg[1].clip(0, hi)) });
		};
		this.addCommand(\send_a, "f", { arg msg; synth.set(\sendA, msg[1].clip(0, 1)) });
		this.addCommand(\send_b, "f", { arg msg; synth.set(\sendB, msg[1].clip(0, 1)) });

		this.addPoll(\hh_line1, { buses[0].getSynchronous });
		this.addPoll(\hh_line2, { buses[1].getSynchronous });
		this.addPoll(\hh_line3, { buses[2].getSynchronous });
		this.addPoll(\hh_wet, { buses[3].getSynchronous });
	}

	free {
		if(synth.notNil) { synth.free; synth = nil };
		if(buses.notNil) { buses.do(_.free); buses = nil };
		if(sinkBus.notNil) { sinkBus.free; sinkBus = nil };
	}
}
