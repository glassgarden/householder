// FxHouseholder: the room as an effect for the norns fx mod, so other scripts can use it as an
// insert or on send a / send b. The Lua side is lib/mod.lua. Three frameworks:
//   vehka/fx (the rack): a native FxUnit named \householder (*rackField), nothing else below applies
//   sixolet/fx and the sonocircuit fork: the v1 plugin interface, duck-typed (the rest of this class)
//
// norns compiles every .sc under dust/code, enabled mod or not. A class that inherits from
// FxBase, or names FxSetup in its code, would break SuperCollider for everyone who runs the
// householder script without the fx mod installed. So this class names neither: it looks FxSetup
// up at runtime, registers only if it's there, and implements the plugin interface that FxSetup
// calls (addSynthdefs, listenOSC) itself. handleSlot follows FxBase, for both framework variants:
//   sonocircuit fork: FxSetup.sendGroup, \FxReplacer (inBus/outBus), replacer after the effect
//   sixolet original: ~sendAGroup/~sendBGroup, \replacer (in/out), effect at the head
//
// The effect is always full wet (mix 1, no bypass): the fx mod's insert dry/wet does the mixing,
// and a send's return is added to the dry signal already on the main bus.

FxHouseholder {
	classvar setup;
	var <syn, <slot, <params, <replacer, <drywet;

	*new {
		^super.new.init;
	}

	init {
		slot = \none;
		drywet = 1;
		params = (size: 0.04, ratio: 0.5, decay: 0.55, tone: 0.5, volume: 1, depth: 1, modtype: 1,
			hicut: 8000, input: 0, noise: 0.2, field: 1, width: 0.5);
	}

	*initClass {
		var rack = \FxUnit.asClass;
		// vehka/fx (the rack): a native unit. Its FxSetup is a v1 shim; don't register there too.
		if(rack.notNil) {
			Class.initClassTree(rack);
			\FxRack.asClass !? { |r| Class.initClassTree(r) };
			rack.register(\householder, { arg in; this.rackField(in) }, (title: "householder", tail: 8));
			^this
		};
		setup = \FxSetup.asClass;
		if(setup.notNil) {
			// FxSetup.initClass resets its plugin list, so it must run before we register
			Class.initClassTree(setup);
			setup.register(this.new);
		};
	}

	// The rack's unit: it supplies the I/O, dry/wet, bypass and fades, and sends param values as
	// the Lua params hold them (see lib/mod.lua), so convert them to engine units here. Options
	// arrive as their 1-based index.
	*rackField { arg in;
		var ctl = (
			volume: \volume_db.kr(0).dbamp,
			size: \size_ms.kr(40) * 0.001,
			hicut: Select.kr((\hicut_i.kr(1) - 1).clip(0, 2), [8000, 4000, 2000]),
			input: Select.kr((\input_i.kr(2) - 1).clip(0, 2), [-6, 0, 6]),
			depth: \depth_i.kr(2) - 1,
			modtype: \modtype_i.kr(2) - 1,
			field: \field_i.kr(2) - 1
		);
		^Engine_Householder.room(in[0], in[1], 1, 0, 1, ctl)[\out]
	}

	subPath { ^"/fx_householder" }
	symbol { ^\fxHouseholder }

	addSynthdefs {
		SynthDef(\fxHouseholder, { arg inBus, outBus;
			var in = In.ar(inBus, 2);
			Out.ar(outBus, Engine_Householder.room(in[0], in[1], 1, 0, 1)[\out]);
		}).add;
	}

	// the fork has a single send group; the original has one per send
	sendGroup { arg which;
		if(setup.respondsTo(\sendGroup)) { ^setup.sendGroup };
		^if(which == \sendA) { ~sendAGroup } { ~sendBGroup };
	}

	handleSlot { arg newSlot;
		var forked = setup.respondsTo(\sendGroup);
		var group, bus;
		if(newSlot == slot) { ^this };
		// after a script change the fx groups (and our nodes) are already gone: freeing a stale
		// node only posts a FAILURE /n_free line, as it does for FxBase
		if(syn.notNil) { syn.free; syn = nil };
		if(replacer.notNil) { replacer.free; replacer = nil };
		switch(newSlot)
		{ \sendA } { group = this.sendGroup(\sendA); bus = ~sendA }
		{ \sendB } { group = this.sendGroup(\sendB); bus = ~sendB }
		{ \insert } {
			group = setup.insertGroup;
			if(group.notNil) {
				if(forked) {
					syn = Synth.new(this.symbol, [\inBus, Server.default.outputBus, \outBus, setup.wet]
						++ params.asPairs, group, \addToTail);
					replacer = Synth.new(\FxReplacer, [\inBus, setup.wet,
						\outBus, Server.default.outputBus, \drywet, drywet], group, \addToTail);
				} {
					replacer = Synth.new(\replacer, [\in, setup.wet,
						\out, Server.default.outputBus, \drywet, drywet], group, \addToTail);
					syn = Synth.new(this.symbol, [\inBus, Server.default.outputBus, \outBus, setup.wet]
						++ params.asPairs, group, \addToHead);
				};
			};
			group = nil; // done
		};
		if(group.notNil and: { bus.notNil }) {
			syn = Synth.new(this.symbol, [\inBus, bus, \outBus, Server.default.outputBus]
				++ params.asPairs, group);
		};
		slot = newSlot;
		"fx_householder: slot %\n".postf(slot);
	}

	listenOSC {
		OSCFunc.new({ arg msg;
			this.handleSlot(msg[1].asSymbol);
		}, this.subPath ++ "/slot");

		OSCFunc.new({ arg msg;
			var key = msg[1].asSymbol, value = msg[2].asFloat;
			if(key == \drywet) {
				drywet = value;
				if(replacer.notNil) { replacer.set(\drywet, value) };
			} {
				params[key] = value;
				if(syn.notNil) { syn.set(key, value) };
			};
		}, this.subPath ++ "/set");
	}
}
