# Pro Control Studio on an Apple Silicon Mac

I've spend 15+ years in pro av. I'm also a Mac person. With Apple Silicon there are some big USB issues using W11 in a VM. 
I use Parallels and want to use Pro Control Studio on my mac. 
Claude helped find where the fix would be and now I can retire the old PC to the shelf for special occasions. 

Use this repo to make ProControl work in a VM on your modern Macbook

## The problem

Windows on an Apple Silicon Mac is the ARM version. Pro Control's USB driver has no ARM version, so:

- the Pro Control Studio installer fails with error `0x80070643`
- the remote never appears under **Device to download to**

Once that is solved, a second problem shows up in Parallels: every other download fails with "An error occured during communications".

This project installs Studio without that driver and uses the USB driver already built into Windows instead. It also adds a small file that stops the failed downloads. It turns off no Windows security features.

## Install

You need Windows 11 in a virtual machine, and the **offline** Pro Control Studio installer from Pro Control. It is not included here.

1. On this page, click **Code > Download ZIP**.
2. In Windows, extract the ZIP to a folder on the `C:` drive, such as `C:\ProControlFix`. Shared Mac folders may not work.
3. Put the Pro Control Studio installer in the same folder.
4. Double-click **Install.cmd** and approve the administrator prompt. If Windows warns about an unknown publisher, choose **More info > Run anyway**.

If Studio is already installed, close it first. Only the fixes are added.

**Installed an earlier version of this fix?** Download the ZIP again and run **Install.cmd** to get the download fix.

## Use

1. Plug in the remote. If asked, connect it to Windows, not the Mac. In Parallels, you can make this permanent under **Settings > Devices > Permanent assignments**.
2. Wait about 15 seconds.
3. Open your project in Studio and click **Download**.

**Back up first:** use **Communications > Get file from device** before you overwrite a remote.

**Firmware updates erase the program on the remote.** Afterwards the remote is listed as "Unknown" until you download your program again. We have done one update, a Pro24.r from 1.7 to 1.9, and it worked. That was before the download fix was added; updating with it in place is untested, and so is **Get file from device**. Studio may offer an update before a download; you can continue without it.

## If something goes wrong

| Problem | Try |
| --- | --- |
| Remote not listed | First check that the Mac sees it: **Apple menu > About This Mac > More Info > System Report > USB** should show the remote by name, such as Pro24.r. If not, try another USB port, cable or adapter |
| Mac sees it, Studio does not | In the Download window, click your program in the top list. If the remote still does not appear, close the Download window and open it again. If that fails, close Studio, unplug the remote for 10 seconds, plug it in, wait 15 seconds, reopen Studio |
| "An error occured during communications" | Close Studio and run **Install.cmd** from the latest ZIP, which includes the download fix. Without it: click **OK** on each message, leave the Download window open, and click **Download to Selected Device** again |
| The error came back after reinstalling Studio | Run **Install.cmd** again |
| Parallels says "Unable to connect" | Click **OK**, check the cable, then choose the remote from the USB icon at the top of the virtual machine window |
| Parallels says the remote is connected, but Windows does not have it | Unplug the remote for 10 seconds, plug it in, then choose it under **Devices > USB** in the Mac menu bar |
| Still not working | Open an issue and attach `C:\Program Files\ProControlUsb\bind.log` |

## The download fix

After some replies from the remote, Studio does one extra 1-byte read to clear a possible empty packet, and ignores the result. In Parallels that read times out, and part of the remote's next reply is then lost. That made every other exchange with the remote fail.

`addon/winusb.dll` sits beside Studio, skips that one read, and passes everything else to Windows' own `winusb.dll`. It does not change Studio's files. The source is in [addon/winusb.c](addon/winusb.c) and `addon/build.sh` rebuilds it. The file is not signed.

| Test | Without it | With it |
| --- | --- | --- |
| Studio finds the remote when the Download window opens | 2 of 4 | 18 of 18 |
| First click on Download to Selected Device | failed | worked (1 download) |

Leave USB 3.0 support turned on in Parallels. With it off, Parallels refused to connect the remote at all.

## What has been tested

| | |
| --- | --- |
| Remote | Pro24.r, firmware 1.7 and 1.9 (Build 87) |
| Studio | 1.8.0 |
| Virtual machine | Parallels Desktop, Windows 11 ARM64 |

The fix also covers the other USB IDs in the vendor's driver (`8000`, `8100`, `8102`), but nobody has tested those. The Pro.rfz uses a different USB chip and is not covered. VMware Fusion and UTM are untested. The script that installs Studio has not been run start to finish on a clean Windows yet; the same steps were done by hand.

## How it works

- `Install.ps1` unpacks the vendor's installer, checks each part against the installer's own checksums, and installs everything except the USB driver.
- `bind.ps1` gives the remote Microsoft's built-in WinUSB driver and adds the interface ID that Studio searches for.
- `addon/winusb.dll` is copied into Studio's folder. If a `winusb.dll` from somewhere else is already there, it is left alone.
- A scheduled task named **Pro Control USB driver** runs `bind.ps1` as SYSTEM when Windows finds a device with no driver. This is needed because Windows treats the remote as new on each USB port. It changes only Pro Control devices that have no driver.

To remove the fix, double-click **Uninstall.cmd**. Studio stays installed.

## Disclaimer

Unofficial. Not affiliated with or supported by Pro Control. Use at your own risk. [MIT license](LICENSE).
