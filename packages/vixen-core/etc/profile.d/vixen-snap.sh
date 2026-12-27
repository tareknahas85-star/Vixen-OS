# Ensure Snap binaries and desktop launchers are discoverable in PATH/XDG_DATA_DIRS.
case ":${PATH}:" in
  *:/snap/bin:*) ;;
  *) [ -d /snap/bin ] && PATH="${PATH}:/snap/bin" ;;
esac
export PATH

case ":${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:" in
  *:/var/lib/snapd/desktop:*) ;;
  *) XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:/var/lib/snapd/desktop" ;;
esac
export XDG_DATA_DIRS
