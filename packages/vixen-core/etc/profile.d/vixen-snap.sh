# Ensure Snap and Flatpak binaries and desktop launchers are discoverable in PATH/XDG_DATA_DIRS.
case ":${PATH}:" in
  *:/snap/bin:*) ;;
  *) [ -d /snap/bin ] && PATH="${PATH}:/snap/bin" ;;
esac
export PATH

for _vdir in /var/lib/snapd/desktop /var/lib/flatpak/exports/share "${HOME}/.local/share/flatpak/exports/share"; do
  case ":${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:" in
    *:"${_vdir}":*) ;;
    *) XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:${_vdir}" ;;
  esac
done
export XDG_DATA_DIRS
