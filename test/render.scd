// usage: sclang -l lang.yaml render.scd <outdir> <out-name> [key value ...]
// NRT-renders \householder_room, full wet, on a short noise burst at 0.1 s then a pulsed 440 Hz
// tone in the left input only from 4 s; key/value pairs set the synth controls at the start.
// Optional "at" pairs: bypass at 7 s when "bypassAt7" is 1.
var dir = thisProcess.argv[0];
var name = thisProcess.argv[1] ? "out.wav";
var pairs = thisProcess.argv.drop(2).clump(2).collect { |kv| [kv[0].asSymbol, kv[1].asFloat] };
var ctl = pairs.reject { |kv| kv[0] == \bypassAt7 }.flatten;
var bypassAt7 = pairs.detect { |kv| kv[0] == \bypassAt7 };
var def = Engine_Householder.synthDef;
var src = SynthDef(\src, { arg out = 4;
	var burst = WhiteNoise.ar(0.5) * EnvGen.ar(Env.perc(0.001, 0.03), Impulse.ar(0) );
	var env = Decay2.ar(Impulse.ar(1.0) * (Sweep.ar > 4), 0.01, 0.4);
	var tone = SinOsc.ar(440) * env * 0.4;
	Out.ar(out, [burst + tone, burst]);
});
var score, opts, events;
def.writeDefFile(dir); src.writeDefFile(dir);
events = [
	[0.0, ['/d_load', dir +/+ "householder_room.scsyndef"]],
	[0.0, ['/d_load', dir +/+ "src.scsyndef"]],
	[0.01, ['/s_new', \householder_room, 1001, 0, 0, \inL, 4, \inR, 5, \out, 0, \mix, 1] ++ ctl],
	[0.1, ['/s_new', \src, 1000, 2, 1001, \out, 4]]
];
if(bypassAt7.notNil and: { bypassAt7[1] > 0 }) { events = events.add([7.0, ['/n_set', 1001, \bypass, 1]]) };
events = events.add([10.0, ['/c_get', 0]]);
score = Score(events);
opts = ServerOptions.new.numOutputBusChannels_(2).numInputBusChannels_(2).sampleRate_(48000);
score.recordNRT(dir +/+ name ++ ".osc", dir +/+ name, nil, 48000, "WAV", "float", opts, "", 10,
	{ "RENDER DONE".postln; 0.exit });
