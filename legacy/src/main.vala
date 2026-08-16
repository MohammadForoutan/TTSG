using Gtk;
using Gdk;
using GLib;
using Gst;

public class Chunk {
    public string text;
    public int start;
    public int end;

    public Chunk(string t, int s, int e) {
        text = t;
        start = s;
        end = e;
    }
}

public class TimedChunk {
    public int start;
    public int end;
    public int64 start_ns;
    public int64 end_ns;

    public TimedChunk(int s, int e, int64 start_time, int64 end_time) {
        start = s;
        end = e;
        start_ns = start_time;
        end_ns = end_time;
    }
}

public class MainWindow : Gtk.Window {
    private Notebook notebook;

    private ComboBoxText lang_combo;
    private ComboBoxText voice_combo;
    private ComboBoxText size_combo;
    private ComboBoxText theme_combo;
    private SpinButton custom_speed_spin;
    private TextView text_view;
    private Button play_button;
    private Button stop_button;
    private SpinButton font_size_spin;
    private TextTag highlight_tag;
    private ComboBoxText settings_lang_combo;
    private ComboBoxText settings_voice_combo;
    private ComboBoxText settings_size_combo;
    private ComboBoxText settings_theme_combo;
    private SpinButton settings_font_size_spin;
    private SpinButton settings_speed_spin;
    private Label settings_status_label;
    private bool stop_requested = false;
    private double playback_speed = 1.0;
    private Pid current_tts_pid = 0;
    private Element? current_playbin = null;
    private Element? current_pitch_filter = null;
    private string settings_path;
    private const int64 HIGHLIGHT_LEAD_NS = 120 * Gst.MSECOND;

    private string[] en_voices = { "en-US-AriaNeural", "en-US-GuyNeural" };
    private string[] fa_voices = { "fa-IR-FaridNeural", "fa-IR-DilaraNeural" };

    public MainWindow() {
        this.title = "Vala Edge-TTS";
        this.set_default_size(900, 620);
        this.destroy.connect(() => Gtk.main_quit());

        var config_dir = Path.build_filename(Environment.get_user_config_dir(), "vala-tts-gnome");
        DirUtils.create_with_parents(config_dir, 0755);
        settings_path = Path.build_filename(config_dir, "settings.ini");

        var css_provider = new Gtk.CssProvider();
        try {
            css_provider.load_from_data("window { font-family: system-ui; }");
            Gtk.StyleContext.add_provider_for_screen(
                Gdk.Screen.get_default(),
                css_provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            );
        } catch (Error e) {
            warning("CSS error: %s", e.message);
        }

        notebook = new Notebook();
        notebook.set_hexpand(true);
        notebook.set_vexpand(true);
        notebook.append_page(build_tts_page(), new Label("Text to Speech"));
        notebook.append_page(build_settings_page(), new Label("Settings"));
        this.add(notebook);

        load_settings();
    }

    private Widget build_tts_page() {
        var root = new Box(Orientation.VERTICAL, 8);
        root.set_margin_top(8);
        root.set_margin_bottom(8);
        root.set_margin_start(8);
        root.set_margin_end(8);

        var grid = new Grid();
        grid.set_row_spacing(6);
        grid.set_column_spacing(6);
        grid.set_hexpand(true);
        grid.set_vexpand(false);

        var lang_label = new Label("Language:");
        grid.attach(lang_label, 0, 0, 1, 1);

        lang_combo = new ComboBoxText();
        lang_combo.append_text("English");
        lang_combo.append_text("Persian");
        lang_combo.set_active(0);
        lang_combo.changed.connect(() => update_voices());
        grid.attach(lang_combo, 1, 0, 1, 1);

        var voice_label = new Label("Voice:");
        grid.attach(voice_label, 2, 0, 1, 1);

        voice_combo = new ComboBoxText();
        grid.attach(voice_combo, 3, 0, 1, 1);

        var size_label = new Label("Chunk Size:");
        grid.attach(size_label, 4, 0, 1, 1);

        size_combo = new ComboBoxText();
        size_combo.append_text("Sentence");
        size_combo.append_text("Paragraph");
        size_combo.append_text("Word");
        size_combo.set_active(0);
        grid.attach(size_combo, 5, 0, 1, 1);

        var theme_label = new Label("Theme:");
        grid.attach(theme_label, 6, 0, 1, 1);

        theme_combo = new ComboBoxText();
        theme_combo.append_text("Auto");
        theme_combo.append_text("Light");
        theme_combo.append_text("Dark");
        theme_combo.set_active(2);
        theme_combo.changed.connect(() => apply_theme());
        grid.attach(theme_combo, 7, 0, 1, 1);

        var font_size_label = new Label("Font Size:");
        grid.attach(font_size_label, 8, 0, 1, 1);

        font_size_spin = new SpinButton.with_range(8, 48, 1);
        font_size_spin.set_value(12);
        font_size_spin.value_changed.connect(() => update_font_size());
        grid.attach(font_size_spin, 9, 0, 1, 1);

        var speed_label = new Label("Speed:");
        grid.attach(speed_label, 10, 0, 1, 1);

        custom_speed_spin = new SpinButton.with_range(0.25, 4.0, 0.05);
        custom_speed_spin.set_value(1.0);
        custom_speed_spin.set_digits(2);
        custom_speed_spin.value_changed.connect(() => apply_speed());
        grid.attach(custom_speed_spin, 11, 0, 1, 1);

        play_button = new Button.with_label("Play");
        play_button.clicked.connect(() => start_playback());
        grid.attach(play_button, 12, 0, 1, 1);

        stop_button = new Button.with_label("Stop");
        stop_button.set_sensitive(false);
        stop_button.clicked.connect(() => request_stop());
        grid.attach(stop_button, 13, 0, 1, 1);

        root.pack_start(grid, false, false, 0);

        var scrolled = new ScrolledWindow(null, null);
        scrolled.set_hexpand(true);
        scrolled.set_vexpand(true);
        text_view = new TextView();
        text_view.set_wrap_mode(WrapMode.WORD_CHAR);
        scrolled.add(text_view);
        root.pack_start(scrolled, true, true, 0);

        var buffer = text_view.get_buffer();
        highlight_tag = new TextTag("highlight");
        highlight_tag.background = "#FFF59D";
        buffer.get_tag_table().add(highlight_tag);

        return root;
    }

    private Widget build_settings_page() {
        var root = new Box(Orientation.VERTICAL, 12);
        root.set_margin_top(16);
        root.set_margin_bottom(16);
        root.set_margin_start(16);
        root.set_margin_end(16);

        var grid = new Grid();
        grid.set_row_spacing(10);
        grid.set_column_spacing(10);
        grid.set_hexpand(false);
        root.pack_start(grid, false, false, 0);

        var lang_label = new Label("Default Language:");
        lang_label.set_halign(Align.START);
        grid.attach(lang_label, 0, 0, 1, 1);

        settings_lang_combo = new ComboBoxText();
        settings_lang_combo.append_text("English");
        settings_lang_combo.append_text("Persian");
        settings_lang_combo.changed.connect(() => update_settings_voices(null));
        grid.attach(settings_lang_combo, 1, 0, 1, 1);

        var voice_label = new Label("Default Voice:");
        voice_label.set_halign(Align.START);
        grid.attach(voice_label, 0, 1, 1, 1);

        settings_voice_combo = new ComboBoxText();
        grid.attach(settings_voice_combo, 1, 1, 1, 1);

        var size_label = new Label("Default Highlight:");
        size_label.set_halign(Align.START);
        grid.attach(size_label, 0, 2, 1, 1);

        settings_size_combo = new ComboBoxText();
        settings_size_combo.append_text("Sentence");
        settings_size_combo.append_text("Paragraph");
        settings_size_combo.append_text("Word");
        grid.attach(settings_size_combo, 1, 2, 1, 1);

        var theme_label = new Label("Default Theme:");
        theme_label.set_halign(Align.START);
        grid.attach(theme_label, 0, 3, 1, 1);

        settings_theme_combo = new ComboBoxText();
        settings_theme_combo.append_text("Auto");
        settings_theme_combo.append_text("Light");
        settings_theme_combo.append_text("Dark");
        grid.attach(settings_theme_combo, 1, 3, 1, 1);

        var font_label = new Label("Default Font Size:");
        font_label.set_halign(Align.START);
        grid.attach(font_label, 0, 4, 1, 1);

        settings_font_size_spin = new SpinButton.with_range(8, 48, 1);
        grid.attach(settings_font_size_spin, 1, 4, 1, 1);

        var speed_label = new Label("Default Speed:");
        speed_label.set_halign(Align.START);
        grid.attach(speed_label, 0, 5, 1, 1);

        settings_speed_spin = new SpinButton.with_range(0.25, 4.0, 0.05);
        settings_speed_spin.set_digits(2);
        grid.attach(settings_speed_spin, 1, 5, 1, 1);

        var buttons = new Box(Orientation.HORIZONTAL, 8);
        var save_button = new Button.with_label("Apply & Save");
        save_button.clicked.connect(() => save_settings_from_controls());
        buttons.pack_start(save_button, false, false, 0);

        var reset_button = new Button.with_label("Reset Defaults");
        reset_button.clicked.connect(() => reset_settings());
        buttons.pack_start(reset_button, false, false, 0);
        root.pack_start(buttons, false, false, 0);

        settings_status_label = new Label("");
        settings_status_label.set_xalign(0.0f);
        root.pack_start(settings_status_label, false, false, 0);

        return root;
    }

    private void update_font_size() {
        if (text_view == null) {
            return;
        }

        var size = (int)font_size_spin.get_value();
        var css_provider = new Gtk.CssProvider();
        try {
            css_provider.load_from_data("textview { font-size: %dpt; }".printf(size));
            var ctx = text_view.get_style_context();
            ctx.add_provider(css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        } catch (Error e) {
            warning("Font CSS error: %s", e.message);
        }
    }

    private void apply_theme() {
        if (theme_combo == null) {
            return;
        }

        var theme = theme_combo.get_active_text();
        var settings = Gtk.Settings.get_default();

        if (theme == "Light") {
            settings.set_property("gtk-application-prefer-dark-theme", false);
            highlight_tag.background = "#FFF59D";
        } else if (theme == "Dark") {
            settings.set_property("gtk-application-prefer-dark-theme", true);
            highlight_tag.background = "#B8860B";
        } else {
            settings.reset_property("gtk-application-prefer-dark-theme");
            var prefer_dark = false;
            settings.get("gtk-application-prefer-dark-theme", out prefer_dark);
            highlight_tag.background = prefer_dark ? "#B8860B" : "#FFF59D";
        }
    }

    private void apply_speed() {
        playback_speed = custom_speed_spin.get_value();
        if (current_pitch_filter != null) {
            current_pitch_filter.set("tempo", playback_speed);
        } else {
            apply_realtime_seek_speed();
        }
    }

    private void load_settings() {
        var language = "English";
        var voice = en_voices[0];
        var chunk_size = "Sentence";
        var theme = "Dark";
        var font_size = 12.0;
        var speed = 1.0;

        var keyfile = new KeyFile();
        try {
            keyfile.load_from_file(settings_path, KeyFileFlags.NONE);
            language = keyfile.get_string("defaults", "language");
            voice = keyfile.get_string("defaults", "voice");
            chunk_size = keyfile.get_string("defaults", "chunk_size");
            theme = keyfile.get_string("defaults", "theme");
            font_size = keyfile.get_double("defaults", "font_size");
            speed = keyfile.get_double("defaults", "speed");
        } catch (Error e) {
        }

        set_combo_text(lang_combo, language);
        update_voices_with_preferred(voice);
        set_combo_text(size_combo, chunk_size);
        set_combo_text(theme_combo, theme);
        font_size_spin.set_value(font_size);
        custom_speed_spin.set_value(speed);

        set_combo_text(settings_lang_combo, language);
        update_settings_voices(voice);
        set_combo_text(settings_size_combo, chunk_size);
        set_combo_text(settings_theme_combo, theme);
        settings_font_size_spin.set_value(font_size);
        settings_speed_spin.set_value(speed);

        apply_theme();
        update_font_size();
        apply_speed();
    }

    private void save_settings_from_controls() {
        var language = settings_lang_combo.get_active_text();
        var voice = settings_voice_combo.get_active_text();
        var chunk_size = settings_size_combo.get_active_text();
        var theme = settings_theme_combo.get_active_text();

        if (language == null) {
            language = "English";
        }
        if (voice == null) {
            voice = language == "Persian" ? fa_voices[0] : en_voices[0];
        }
        if (chunk_size == null) {
            chunk_size = "Sentence";
        }
        if (theme == null) {
            theme = "Dark";
        }

        set_combo_text(lang_combo, language);
        update_voices_with_preferred(voice);
        set_combo_text(size_combo, chunk_size);
        set_combo_text(theme_combo, theme);
        font_size_spin.set_value(settings_font_size_spin.get_value());
        custom_speed_spin.set_value(settings_speed_spin.get_value());

        apply_theme();
        update_font_size();
        apply_speed();
        save_settings(language, voice, chunk_size, theme, settings_font_size_spin.get_value(), settings_speed_spin.get_value());
        settings_status_label.set_text("Saved.");
    }

    private void save_settings(string language, string voice, string chunk_size, string theme, double font_size, double speed) {
        var keyfile = new KeyFile();
        keyfile.set_string("defaults", "language", language);
        keyfile.set_string("defaults", "voice", voice);
        keyfile.set_string("defaults", "chunk_size", chunk_size);
        keyfile.set_string("defaults", "theme", theme);
        keyfile.set_double("defaults", "font_size", font_size);
        keyfile.set_double("defaults", "speed", speed);

        size_t length = 0;
        try {
            var data = keyfile.to_data(out length);
            FileUtils.set_contents(settings_path, data, (ssize_t) length);
        } catch (Error e) {
            settings_status_label.set_text("Could not save settings: %s".printf(e.message));
        }
    }

    private void reset_settings() {
        set_combo_text(settings_lang_combo, "English");
        update_settings_voices(en_voices[0]);
        set_combo_text(settings_size_combo, "Sentence");
        set_combo_text(settings_theme_combo, "Dark");
        settings_font_size_spin.set_value(12.0);
        settings_speed_spin.set_value(1.0);
        save_settings_from_controls();
    }

    private void request_stop() {
        stop_requested = true;
        if (current_tts_pid != 0) {
            Posix.kill((Posix.pid_t) current_tts_pid, Posix.Signal.TERM);
        }
        if (current_playbin != null) {
            current_playbin.set_state(State.NULL);
        }
        current_pitch_filter = null;
    }

    private void update_voices() {
        update_voices_with_preferred(null);
    }

    private void update_voices_with_preferred(string? preferred_voice) {
        if (voice_combo == null) {
            return;
        }

        voice_combo.remove_all();
        var lang = lang_combo.get_active_text();
        if (lang == "English") {
            foreach (var v in en_voices) {
                voice_combo.append_text(v);
            }
        } else {
            foreach (var v in fa_voices) {
                voice_combo.append_text(v);
            }
        }

        if (preferred_voice == null || !set_combo_text(voice_combo, preferred_voice)) {
            voice_combo.set_active(0);
        }
    }

    private void update_settings_voices(string? preferred_voice) {
        if (settings_voice_combo == null) {
            return;
        }

        settings_voice_combo.remove_all();
        var lang = settings_lang_combo.get_active_text();
        if (lang == "Persian") {
            foreach (var v in fa_voices) {
                settings_voice_combo.append_text(v);
            }
        } else {
            foreach (var v in en_voices) {
                settings_voice_combo.append_text(v);
            }
        }

        if (preferred_voice == null || !set_combo_text(settings_voice_combo, preferred_voice)) {
            settings_voice_combo.set_active(0);
        }
    }

    private bool set_combo_text(ComboBoxText combo, string value) {
        string[] values;
        if (combo == lang_combo || combo == settings_lang_combo) {
            values = { "English", "Persian" };
        } else if (combo == size_combo || combo == settings_size_combo) {
            values = { "Sentence", "Paragraph", "Word" };
        } else if (combo == theme_combo || combo == settings_theme_combo) {
            values = { "Auto", "Light", "Dark" };
        } else {
            var lang = combo == settings_voice_combo ? settings_lang_combo.get_active_text() : lang_combo.get_active_text();
            values = lang == "Persian" ? fa_voices : en_voices;
        }

        for (int i = 0; i < values.length; i++) {
            if (values[i] == value) {
                combo.set_active(i);
                return true;
            }
        }

        return false;
    }

    private void start_playback() {
        var buf = text_view.get_buffer();
        TextIter start_iter;
        TextIter end_iter;

        bool has_selection = buf.get_selection_bounds(out start_iter, out end_iter);
        if (!has_selection) {
            buf.get_bounds(out start_iter, out end_iter);
        }

        var text = buf.get_text(start_iter, end_iter, false);
        if (text.strip().length == 0) {
            return;
        }

        var size_mode = size_combo.get_active_text();
        var chunks = split_into_chunks(text, size_mode);
        if (chunks.length == 0) {
            chunks = new Chunk[1];
            chunks[0] = new Chunk(text, 0, utf8_char_count(text, text.length));
        }
        var voice = voice_combo.get_active_text();
        if (voice == null) {
            voice = en_voices[0];
        }

        stop_requested = false;
        play_button.set_sensitive(false);
        stop_button.set_sensitive(true);

        int selection_start = start_iter.get_offset();

        new Thread<int>("playback", () => {
            var tmp = "/tmp";
            var timestamp = (long)GLib.get_monotonic_time();
            var out_path = "%s/vala_tts_full_%ld.mp3".printf(tmp, timestamp);
            var timings_path = "%s/vala_tts_full_%ld.tsv".printf(tmp, timestamp);
            if (!synthesize_chunk(text, voice, out_path, timings_path) || stop_requested) {
                finish_playback_ui();
                return 0;
            }
            var timed_chunks = size_mode == "Word" ? load_timed_chunks(timings_path, chunks) : new TimedChunk[0];

            var playbin = ElementFactory.make("playbin", "playbin");
            if (playbin == null) {
                warning("Could not create playbin");
                finish_playback_ui();
                return 0;
            }
            current_playbin = playbin;
            var uses_pitch_filter = configure_pitch_preserving_speed(playbin);

            playbin.set("uri", "file://%s".printf(out_path));
            playbin.set_state(State.PLAYING);

            if (!uses_pitch_filter && playback_speed != 1.0) {
                Thread.usleep(100000);
                apply_realtime_seek_speed();
            }

            var bus = playbin.get_bus();
            bool playing = true;
            int last_highlight_index = -1;
            int64 duration = 0;
            while (playing && !stop_requested) {
                int64 position = 0;
                if (duration <= 0) {
                    playbin.query_duration(Gst.Format.TIME, out duration);
                }
                if (duration > 0 && playbin.query_position(Gst.Format.TIME, out position)) {
                    var highlight_position = position + HIGHLIGHT_LEAD_NS;
                    Chunk? chunk = null;
                    int highlight_index = -1;

                    if (timed_chunks.length > 0) {
                        highlight_index = timed_highlight_index_for_position(timed_chunks, highlight_position);
                        if (highlight_index >= 0) {
                            var timed_chunk = timed_chunks[highlight_index];
                            chunk = new Chunk("", timed_chunk.start, timed_chunk.end);
                        }
                    } else {
                        highlight_index = highlight_index_for_position(chunks, highlight_position, duration);
                        if (highlight_index >= 0) {
                            chunk = chunks[highlight_index];
                        }
                    }

                    if (chunk != null && highlight_index != last_highlight_index) {
                        highlight_range(selection_start + chunk.start, selection_start + chunk.end);
                        last_highlight_index = highlight_index;
                    }
                }

                var msg = bus.timed_pop_filtered(20 * Gst.MSECOND, Gst.MessageType.EOS | Gst.MessageType.ERROR);
                if (msg != null) {
                    if (msg.type == Gst.MessageType.EOS || msg.type == Gst.MessageType.ERROR) {
                        playing = false;
                    }
                }
            }

            playbin.set_state(State.NULL);
            current_playbin = null;
            current_pitch_filter = null;
            finish_playback_ui();

            return 0;
        });
    }

    private void finish_playback_ui() {
        current_tts_pid = 0;
        current_playbin = null;
        current_pitch_filter = null;
        Idle.add(() => {
            var buf = text_view.get_buffer();
            TextIter s;
            TextIter e;
            buf.get_bounds(out s, out e);
            buf.remove_tag(highlight_tag, s, e);
            play_button.set_sensitive(true);
            stop_button.set_sensitive(false);
            return false;
        });
    }

    private bool configure_pitch_preserving_speed(Element playbin) {
        var pitch_filter = ElementFactory.make("pitch", "pitch");
        if (pitch_filter == null) {
            warning("GStreamer pitch plugin not available; speed changes may alter pitch.");
            return false;
        }

        pitch_filter.set("pitch", 1.0);
        pitch_filter.set("rate", 1.0);
        pitch_filter.set("tempo", playback_speed);
        playbin.set("audio-filter", pitch_filter);
        current_pitch_filter = pitch_filter;
        return true;
    }

    private void apply_realtime_seek_speed() {
        if (current_playbin == null) {
            return;
        }

        int64 position = 0;
        if (!current_playbin.query_position(Gst.Format.TIME, out position)) {
            return;
        }

        var seek_event = new Gst.Event.seek(
            playback_speed,
            Gst.Format.TIME,
            Gst.SeekFlags.FLUSH | Gst.SeekFlags.ACCURATE,
            Gst.SeekType.SET,
            position,
            Gst.SeekType.NONE,
            -1
        );
        current_playbin.send_event(seek_event);
    }

    private bool synthesize_chunk(string text, string voice, string out_path, string timings_path) {
        var cwd = GLib.Environment.get_current_dir();
        var worker_path = Path.build_filename(cwd, "tts_worker.py");
        string[] argv = {
            "python3",
            worker_path,
            "--voice",
            voice,
            "--text",
            text,
            "--out",
            out_path,
            "--timings",
            timings_path,
            null
        };

        Pid pid;
        try {
            Process.spawn_async(
                cwd,
                argv,
                null,
                SpawnFlags.DO_NOT_REAP_CHILD | SpawnFlags.SEARCH_PATH,
                null,
                out pid
            );
        } catch (Error e) {
            warning("TTS Error: %s", e.message);
            current_tts_pid = 0;
            return false;
        }

        current_tts_pid = pid;
        int status = 0;
        Posix.waitpid((Posix.pid_t) pid, out status, 0);
        Process.close_pid(pid);
        current_tts_pid = 0;

        if (stop_requested) {
            return false;
        }

        if (status != 0) {
            warning("TTS worker exited with status %d", status);
            return false;
        }

        return true;
    }

    private TimedChunk[] load_timed_chunks(string timings_path, Chunk[] chunks) {
        string contents;
        try {
            FileUtils.get_contents(timings_path, out contents);
        } catch (Error e) {
            return new TimedChunk[0];
        }

        var list = new GLib.List<TimedChunk>();
        var lines = contents.split("\n");
        int chunk_index = 0;

        foreach (var line in lines) {
            if (chunk_index >= chunks.length || line.strip().length == 0) {
                continue;
            }

            var fields = line.split("\t");
            if (fields.length < 2) {
                continue;
            }

            int64 start_ns = 0;
            int64 duration_ns = 0;
            if (!int64.try_parse(fields[0], out start_ns) || !int64.try_parse(fields[1], out duration_ns)) {
                continue;
            }

            var chunk = chunks[chunk_index++];
            list.append(new TimedChunk(chunk.start, chunk.end, start_ns, start_ns + duration_ns));
        }

        var arr = new TimedChunk[list.length()];
        int i = 0;
        foreach (var item in list) {
            arr[i++] = item;
        }
        return arr;
    }

    private void highlight_range(int actual_start, int actual_end) {
        Idle.add(() => {
            var buf = text_view.get_buffer();
            TextIter s;
            TextIter e;
            buf.get_bounds(out s, out e);
            buf.remove_tag(highlight_tag, s, e);
            buf.get_iter_at_offset(out s, actual_start);
            buf.get_iter_at_offset(out e, actual_end);
            buf.apply_tag(highlight_tag, s, e);
            return false;
        });
    }

    private int highlight_index_for_position(Chunk[] chunks, int64 position, int64 duration) {
        if (chunks.length == 0 || duration <= 0) {
            return -1;
        }

        var progress = (double) position / (double) duration;
        if (progress < 0.0) {
            progress = 0.0;
        } else if (progress > 1.0) {
            progress = 1.0;
        }

        var first = chunks[0];
        var last = chunks[chunks.length - 1];
        var text_span = last.end - first.start;
        if (text_span <= 0) {
            return 0;
        }

        var target_offset = first.start + (int) (progress * text_span);
        int previous_index = -1;
        for (int i = 0; i < chunks.length; i++) {
            if (target_offset >= chunks[i].start && target_offset < chunks[i].end) {
                return i;
            }
            if (target_offset < chunks[i].start) {
                return previous_index >= 0 ? previous_index : i;
            }
            previous_index = i;
        }

        return chunks.length - 1;
    }

    private int timed_highlight_index_for_position(TimedChunk[] chunks, int64 position) {
        if (chunks.length == 0) {
            return -1;
        }

        for (int i = 0; i < chunks.length; i++) {
            if (position >= chunks[i].start_ns && position < chunks[i].end_ns) {
                return i;
            }
            if (position < chunks[i].start_ns) {
                return -1;
            }
        }

        return -1;
    }

    private Chunk[] split_into_chunks(string text, string mode) {
        var list = new GLib.List<Chunk>();

        if (mode == "Paragraph") {
            collect_regex_chunks(text, "\\S(?:.|\\n)*?(?=\\n\\s*\\n|$)", ref list);
        } else if (mode == "Word") {
            collect_regex_chunks(text, "\\S+", ref list);
        } else {
            collect_regex_chunks(text, "\\S[^.!?؟。\\n]*(?:[.!?؟。]+|$)", ref list);
        }

        var arr = new Chunk[list.length()];
        int i = 0;
        foreach (var item in list) {
            arr[i++] = item;
        }
        return arr;
    }

    private void collect_regex_chunks(string text, string pattern, ref GLib.List<Chunk> list) {
        try {
            var regex = new Regex(pattern);
            MatchInfo match_info;
            if (!regex.match(text, 0, out match_info)) {
                return;
            }

            do {
                int start_byte;
                int end_byte;
                match_info.fetch_pos(0, out start_byte, out end_byte);
                if (start_byte < 0 || end_byte <= start_byte) {
                    continue;
                }

                var chunk_text = text.substring(start_byte, end_byte - start_byte);
                if (chunk_text.strip().length == 0) {
                    continue;
                }

                var start_chars = utf8_char_count(text, start_byte);
                var end_chars = utf8_char_count(text, end_byte);
                list.append(new Chunk(chunk_text, start_chars, end_chars));
            } while (match_info.next());
        } catch (Error e) {
            warning("Chunk split error: %s", e.message);
        }
    }

    private int utf8_char_count(string text, int byte_len) {
        if (byte_len <= 0) {
            return 0;
        }
        return (int) text.substring(0, byte_len).char_count();
    }

    public static int main(string[] args) {
        Gtk.init(ref args);
        Gst.init(ref args);

        var win = new MainWindow();
        win.show_all();
        Gtk.main();
        return 0;
    }
}
