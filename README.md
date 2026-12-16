# Ys Origin Save Converter (Switch ↔ PC)

Converts Ys Origin story saves (`yso_00.bin`, `yso_01.bin`, …) between the Nintendo Switch and Windows PC versions, in either direction.

It is a single batch file with nothing to install. It uses the Windows PowerShell that ships with Windows 10 and 11.

## Download

Get the zip from the **Releases** section of this page (or **Code → Download ZIP**) and extract it.

## How to use

1. Copy your `yso_##.bin` save files into the same folder as `convert_ys_origin_save.bat`.
2. Double-click the `.bat` file. The direction is detected for each file:
   - Switch saves are converted into a new `converted_pc` folder.
   - PC saves are converted into a new `converted_switch` folder.
3. Back up the saves at the destination, then copy the converted files there.

Your original files are never modified.

### Where the saves are

- **PC:** usually `%USERPROFILE%\Saved Games\FALCOM\yso_win`. If you use Steam, turn off Steam Cloud for the game first so it does not restore the old files.
- **Switch:** export and restore them with a save manager such as JKSV or Checkpoint, which needs a Switch that can run homebrew. Keep an untouched backup of your original save.

Windows may warn you about running a downloaded `.bat` file. It is plain text, so you can open it in Notepad and read it first.

## What it changes

| | Switch | PC |
|---|---|---|
| Version number at `0x04` | `3` | `1` |
| File size | 8,140 bytes (four extra `00` bytes) | 8,136 bytes |
| Location field at `0x90` | code such as `save_03__87` | area name such as `12F - Devil's Corridor` |

Level, items and progress are not edited, and neither checksum covers the bytes that change.

The area name comes from the map ID at `0x264`, and the number in a Switch code is that same ID. All the Switch codes examined began with `save_03__`, so the tool assumes this for every save point. Map IDs that are not in the PC name list keep their Switch code.

## What the script does, step by step

1. Looks in its own folder for files named `yso_` + two digits + `.bin`.
2. Identifies each as PC (version 1, 8,136 bytes) or Switch (version 3, 8,140 bytes, ending in four zeros).
3. Checks the `YsO` signature, the size field (`0x1FC8`) and both CRC-32 checksums. Files that fail are skipped with a reason.
4. Changes the version number and file size for the other platform.
5. Translates the location field and rescrambles the block that holds it.
6. Writes the result to `converted_pc` or `converted_switch`, replacing any earlier output of the same name.

It does not access the network. The file is both batch and PowerShell: the short batch section at the top starts PowerShell, which runs the rest of the same file.

## File format notes

Worked out from the PC executable's save loader. All numbers are little-endian.

| Offset | Size | Contents |
|---|---|---|
| `0x00` | 4 | `YsO\0` |
| `0x04` | 4 | Version |
| `0x08` | 4 | `0x1FC8` |
| `0x0C` | 4 | CRC-32 of stored bytes `0x30`–`0x5F` |
| `0x10` | 4 | Scrambling key for `0x30`–`0xCF` |
| `0x20` | 16 | `Nacci,Kill`, zero-padded |
| `0x30` | 160 | Scrambled block 1 |
| `0xC0` | 4 | (inside block 1) Scrambling key for block 2 |
| `0xC4` | 4 | (inside block 1) CRC-32 of stored bytes `0xD0`–`0x1FC7` |
| `0xD0` | 7,928 | Scrambled block 2 |

Descrambling, for each byte of a block in order (nothing is done if the key is 0):

```
key  = (key * 0x3D09) mod 2^32
byte = (byte - ((key >> 16) & 0xFF)) mod 256
```

## Tested with

- **Switch → PC:** converted saves load and show the correct area names. Saving over them and making new saves also works.
- **PC → Switch:** converted saves work on Switch.

All testing so far is by one player. Other game versions, stores, regions and languages have not been tested. If a file is skipped or fails to load, please open an issue and say which direction you were converting and what the game showed.

## Good to know

- On PC, the load menu draws short location names (such as `Tower Summit`) in larger text. The game does this itself.
- `record.tp` and `record.ta2` are not handled. In the copies examined, both platforms used the same format.

## Disclaimer

Unofficial fan tool, not affiliated with or endorsed by Nihon Falcom or any publisher. Back up your saves before using it. Use at your own risk.
