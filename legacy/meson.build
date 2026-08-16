project('vala-tts-gnome', 'vala', version : '0.1')

glib_dep = dependency('glib-2.0')
gtk_dep = dependency('gtk+-3.0')
gdk_dep = dependency('gdk-3.0')
gst_dep = dependency('gstreamer-1.0')
gio_dep = dependency('gio-2.0')

executable('vala-tts-gnome', 'src/main.vala',
  dependencies : [glib_dep, gtk_dep, gdk_dep, gst_dep, gio_dep],
  vala_args : ['--pkg=gio-2.0', '--pkg=posix'],
  install : true)
