Name: vinyl-tone
Version: %{vt_version}
Release: 1
Summary: Real-time vinyl effects for PipeWire
License: MIT
URL: https://github.com/EugeneFender/vinyl-tone
Requires: python3
Requires: ca-certificates
Requires: glib2
Requires: cairo
Requires: gdk-pixbuf2
Recommends: /usr/bin/curl
Requires: pipewire >= 0.3.65
Requires: pipewire-pulseaudio
Requires: pulseaudio-utils
Requires: (gtk3 >= 3.24 or (qt6-qtbase-gui >= 6.4 and qt6-qtbase >= 6.4))
Requires: libstdc++ >= 12
Requires: glibc >= 2.36
Requires: pipewire-libs >= 0.3.65
# The two programs are alternatives. SONAME autodeps would require both.
%global __requires_exclude_from ^%{_bindir}/vinyl-tone-(gtk|qt)$
%global _build_id_links none
%global debug_package %{nil}

%description
Stereo virtual output with five-band parametric equalization,
record surface noise, wow, flutter and five tube amplifier models.

%install
mkdir -p %{buildroot}
cp -a %{vt_root}/usr %{buildroot}/

%files
%{_bindir}/vinyl-tone
%{_bindir}/vinyl-tone-qt
%{_bindir}/vinyl-tone-gtk
%{_datadir}/vinyl-tone
%{_datadir}/applications/vinyl-tone.desktop
%{_datadir}/icons/hicolor/64x64/apps/vinyl-tone.png
%license %{_datadir}/doc/vinyl-tone/copyright
