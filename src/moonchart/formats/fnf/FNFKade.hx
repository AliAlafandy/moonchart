package moonchart.formats.fnf;

import moonchart.backend.FormatData;
import moonchart.backend.Timing;
import moonchart.backend.Util;
import moonchart.formats.BasicFormat;
import moonchart.formats.fnf.FNFGlobal;
import moonchart.formats.fnf.legacy.FNFLegacy;

using StringTools;

/**
 * NOTE: This is the Kade Engine 1.8 format
 * For older versions of Kade Engine use FNFLegacy instead
 */
class FNFKade extends BasicJsonFormat<{song:FNFKadeFormat}, FNFKadeMeta>
{
	public static function __getFormat():FormatData
	{
		return {
			ID: FNF_KADE,
			name: "FNF (Kade Engine)",
			description: "Dead as fuck.",
			extension: "json",
			hasMetaFile: POSSIBLE,
			metaFileExtension: "json",
			specialValues: ['"noteStyle":', '"chartVersion":', '"eventObjects":'],
			handler: FNFKade
		}
	}

	public static inline var KADE_INIT_BPM:String = "Init BPM";
	public static inline var KADE_MID_BPM:String = "FNF BPM Change ";
	public static inline var KADE_BPM_CHANGE:String = "BPM Change";

	var legacy:FNFLegacy;

	public function new(?data:{song:FNFKadeFormat})
	{
		super({timeFormat: MILLISECONDS, supportsDiffs: false, supportsEvents: false}); // keeping events false for now
		this.data = data;

		legacy = new FNFLegacy();
	}

	override function fromBasicFormat(chart:BasicChart, ?diff:FormatDifficulty):FNFKade
	{
		legacy.fromBasicFormat(chart, diff);
		var fnfData = legacy.data.song;

		var chartResolve = resolveDiffsNotes(chart, diff);
		var diff:String = chartResolve.diffs[0];
		var diffChart:Array<BasicNote> = chartResolve.notes.get(diff);

		var measures = Timing.divideNotesToMeasures(diffChart, chart.data.events, chart.meta.bpmChanges);
		var meta = chart.meta;

		var kadeSections:Array<FNFKadeSection> = [];

		var didInitBpm:Bool = false;
		var kadeEvents:Array<FNFKadeEvent> = [];

		var beatAccumulator:Float = 0;

		for (i in 0...fnfData.notes.length)
		{
			var basicSection = measures[i];
			if (basicSection == null)
				continue;

			var fnfSection = fnfData.notes[i];
			var kadeNotes:Array<FNFKadeNote> = [];

			if (basicSection.bpmChanges.length > 0)
			{
				var curEVBeat:Float = beatAccumulator;
				var curEVStartTime:Float = basicSection.startTime;
				var curBPM:Float = basicSection.bpm;

				for (change in basicSection.bpmChanges)
				{
					var evBeat:Float = getBeatFromBPMChange(curEVBeat, change.time, curEVStartTime, curBPM);
					kadeEvents.push({
						name: didInitBpm ? (KADE_MID_BPM + i) : KADE_INIT_BPM,
						position: evBeat,
						value: change.bpm,
						type: KADE_BPM_CHANGE
					});

					curEVBeat = evBeat;
					curEVStartTime = change.time;
					curBPM = change.bpm;

					didInitBpm = true;
				}
			}

			for (note in fnfSection.sectionNotes)
			{
				var kadeNote:FNFKadeNote = [note.time, note.lane, note.length, fnfSection.altAnim, 0];
				kadeNotes.push(kadeNote);
			}

			var kadeSection:FNFKadeSection = {
				startTime: basicSection.startTime,
				endTime: basicSection.endTime,
				sectionNotes: kadeNotes,
				lengthInSteps: fnfSection.lengthInSteps,
				mustHitSection: fnfSection.mustHitSection,
			}

			beatAccumulator += basicSection.beatsPerMeasure;

			kadeSections.push(kadeSection);
		}

		// for ()

		/* Kade engine 1.8 is hardcoded to have only 2 event types, so idk if i should add this,,.
			chart.data.events = legacy.filterEvents(chart.data.events);

			for (event in chart.data.events)
			{
				kadeEvents.push({
					name: "Ported Events",
					position: event.time,
					value: 0,
					type: event.name
				});
		}*/

		this.data = {
			song: {
				songName: fnfData.song,
				songId: resolveKadeId(fnfData.song),
				chartVersion: "KE1",

				offset: Std.int(meta.offset ?? 0.0),
				notes: kadeSections,
				eventObjects: kadeEvents,
				speed: meta.scrollSpeeds.get(diff) ?? 1.0,
				bpm: fnfData.bpm,

				player1: meta.extraData.get(PLAYER_1) ?? "bf",
				player2: meta.extraData.get(PLAYER_2) ?? "dad",
				gfVersion: meta.extraData.get(PLAYER_3) ?? "gf",
				stage: meta.extraData.get(STAGE) ?? "stage",

				needsVoices: meta.extraData.get(NEEDS_VOICES) ?? true,
				validScore: true,
				noteStyle: "normal" // TODO: make this compatible between formats that support skins
			}
		}

		return this;
	}

	function resolveKadeId(title:String):String
	{
		return title.toLowerCase().replace(" ", "").replace(".", "");
	}

	override function getNotes(?diff:String):Array<BasicNote>
	{
		var notes:Array<BasicNote> = [];
		var sections:Array<FNFKadeSection> = data.song.notes;
		if (sections == null)
			return notes;

		for (section in sections)
		{
			var sectionNotes:Array<FNFKadeNote> = section.sectionNotes;
			if (sectionNotes == null)
				continue;

			var mustHit:Null<Bool> = section.mustHitSection;
			if (mustHit == null)
				mustHit = FNFLegacy.FNF_LEGACY_DEFAULT_MUSTHIT;

			for (note in sectionNotes)
			{
				if (note == null)
					continue;

				var lane:Int = FNFLegacy.mustHitLane(mustHit, note.lane);
				var type:String = note.isAlt ? ALT_ANIM : DEFAULT;

				notes.push({
					time: note.time,
					lane: lane,
					length: note.length,
					type: type
				});
			}
		}

		Timing.sortNotes(notes);

		return notes;
	}

	override function getEvents():Array<BasicEvent>
	{
		var events:Array<BasicEvent> = [];
		var sections:Array<FNFKadeSection> = data.song.notes;
		if (sections == null)
			return events;

		var lastMustHit:Bool = FNFLegacy.FNF_LEGACY_DEFAULT_MUSTHIT;

		var curTime:Float = 0;
		var curBpm:Float = resolveFloat(data.song.bpm, 120);
		if (curBpm <= 0)
			curBpm = 120;

		for (section in sections)
		{
			var start:Null<Float> = section.startTime;
			if (start == null)
				start = curTime;

			var mustHit:Null<Bool> = section.mustHitSection;
			if (mustHit == null)
				mustHit = FNFLegacy.FNF_LEGACY_DEFAULT_MUSTHIT;

			if (lastMustHit != mustHit)
			{
				events.push(FNFLegacy.makeMustHitSectionEvent(start, mustHit));
				lastMustHit = mustHit;
			}

			var sectionBpm:Null<Float> = section.bpm;
			if (section.changeBPM && sectionBpm != null && sectionBpm > 0)
				curBpm = sectionBpm;

			var lengthInSteps:Null<Int> = section.lengthInSteps;
			var beats:Float = (lengthInSteps == null ? 16 : lengthInSteps) / 4;
			curTime = start + Timing.measureCrochet(curBpm, beats);
		}

		return events;
	}

	override function getChartMeta():BasicMetaData
	{
		var bpmChanges:Array<BasicBPMChange> = [];

		var songBpm:Float = resolveFloat(data.song.bpm, 120);
		if (songBpm <= 0)
			songBpm = 120;

		var events:Array<FNFKadeEvent> = data.song.eventObjects;
		var bpmEvents:Array<FNFKadeEvent> = [];

		if (events != null)
		{
			for (event in events)
			{
				if (event == null || event.type != KADE_BPM_CHANGE)
					continue;

				bpmEvents.push(event);
			}
		}

		bpmEvents.sort(function(a, b)
		{
			var posA:Float = resolveFloat(a.position, 0);
			var posB:Float = resolveFloat(b.position, 0);
			return posA < posB ? -1 : (posA > posB ? 1 : 0);
		});

		var firstPos:Float = (bpmEvents.length <= 0) ? 0 : resolveFloat(bpmEvents[0].position, 0);
		if (bpmEvents.length <= 0 || firstPos > 0)
			bpmChanges.push({time: 0.0, bpm: songBpm, stepsPerBeat: 4, beatsPerMeasure: 4});

		var curBeat:Float = 0;
		var curTime:Float = 0;
		var curBPM:Float = songBpm;
		for (event in bpmEvents)
		{
			// Kade BPM Change Position is measured in beats, we gotta transform the beats to ms for compatibility
			var position:Float = resolveFloat(event.position, 0);
			if (position < curBeat)
				position = curBeat;

			var bpm:Float = resolveFloat(event.value, curBPM);
			if (bpm <= 0)
				bpm = curBPM;

			var event_time_ms:Float = getTimeFromKadeBPMChange(curTime, position, curBeat, curBPM);

			bpmChanges.push({
				time: event_time_ms,
				bpm: bpm,
				stepsPerBeat: 4,
				beatsPerMeasure: 4
			});

			curTime = event_time_ms;
			curBeat = position;
			curBPM = bpm;
		}

		return {
			title: data.song.songName ?? data.song.song,
			bpmChanges: bpmChanges,
			offset: resolveFloat(data.song.offset, 0.0),
			scrollSpeeds: [diffs[0] => data.song.speed],
			extraData: [
				PLAYER_1 => data.song.player1,
				PLAYER_2 => data.song.player2,
				PLAYER_3 => data.song.gfVersion,
				STAGE => data.song.stage,
				NEEDS_VOICES => data.song.needsVoices,
				LANES_LENGTH => 8,
				STRUMLINE_LANES => 2,
				STRUMLINE_KEYS => 4,
			]
		}
	}

	public override function fromFile(path:String, ?meta:String, ?diff:FormatDifficulty):FNFKade
	{
		if (meta != null)
			meta = Util.getText(meta);

		return fromJson(Util.getText(path), meta, diff);
	}

	public override function fromJson(data:String, ?meta:String, ?diff:FormatDifficulty):FNFKade
	{
		super.fromJson(data, meta, diff);

		var song:Null<FNFKadeFormat> = (this.data == null) ? null : this.data.song;
		if (song == null)
			throw "Could not read this file as a Kade Engine chart.";

		var title:String = song.songName ?? song.song;

		if (this.meta == null)
			this.meta = {
				name: title,
				offset: song.offset
			}

		var metaName:String = this.meta.name;
		var metaOffset:Null<Int> = this.meta.offset;

		if (metaName != null)
			song.songName = metaName;
		else if (song.songName == null)
			song.songName = title;

		if (metaOffset != null)
			song.offset = metaOffset;

		return this;
	}

	private static function getBeatFromBPMChange(beatOffset:Float, time:Float, startTime:Float, bpm:Float):Float
	{
		return beatOffset + ((time - startTime) / Timing.crochet(bpm));
	}

	private static function getTimeFromKadeBPMChange(timeOffset:Float, beat:Float, startBeat:Float, bpm:Float):Float
	{
		return timeOffset + ((beat - startBeat) * Timing.crochet(bpm));
	}

	private static function resolveFloat(value:Dynamic, fallback:Float):Float
	{
		if (value == null)
			return fallback;

		var resolved:Float = value;
		return resolved;
	}
}

typedef FNFKadeFormat =
{
	songName:String,
	?song:String,
	songId:String,
	chartVersion:String,

	offset:Int,
	notes:Array<FNFKadeSection>,
	eventObjects:Array<FNFKadeEvent>,
	speed:Float,
	bpm:Float,

	player1:String,
	player2:String,
	gfVersion:String,
	stage:String,

	needsVoices:Bool,
	validScore:Bool,
	noteStyle:String,
}

typedef FNFKadeSection =
{
	startTime:Float,
	endTime:Float,
	sectionNotes:Array<FNFKadeNote>,
	lengthInSteps:Int,
	mustHitSection:Bool,
	?bpm:Float,
	?changeBPM:Bool
}

abstract FNFKadeNote(Array<Dynamic>) from Array<Dynamic> to Array<Dynamic>
{
	public var time(get, never):Float;
	public var lane(get, never):Int;
	public var length(get, never):Float;
	public var isAlt(get, never):Bool;
	public var beat(get, never):Float;

	inline function get_time():Float
		return this[0] ?? 0;

	inline function get_lane():Int
		return this[1] ?? 0;

	inline function get_length():Float
		return this[2] ?? 0;

	inline function get_isAlt():Bool
	{
		var value:Dynamic = this[3];
		return value != null && value != false && value != 0;
	}

	inline function get_beat():Float
		return this[4] ?? 0;
}

typedef FNFKadeEvent =
{
	name:String,
	position:Float,
	value:Float,
	type:String
}

typedef FNFKadeMeta =
{
	?name:String,
	?offset:Int,
}
