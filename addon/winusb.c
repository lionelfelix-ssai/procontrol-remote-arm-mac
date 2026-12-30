/*
 * winusb.dll add-on for Pro Control Studio. 32-bit; belongs beside ProControlStudio.exe.
 *
 * After a reply whose length is a multiple of 64 bytes, Studio sets a 200 ms timeout
 * and reads 1 more byte, to clear a possible zero-length packet. It ignores the result.
 * In a Parallels virtual machine that read times out, and a packet of the
 * NEXT reply is then lost, so every other exchange with the remote fails.
 *
 * This file skips that one read. Every other call goes unchanged to Windows' own winusb.dll.
 * To undo it, delete this file.
 */
typedef void *HANDLE;
typedef unsigned long DWORD;
typedef int BOOL;
typedef unsigned char BYTE;
typedef unsigned short WCHAR;
#define API __stdcall
#define IMP __declspec(dllimport)
#define PIPE_TRANSFER_TIMEOUT 3
#define ERROR_SEM_TIMEOUT 121
#define ERROR_MOD_NOT_FOUND 126

IMP HANDLE API LoadLibraryW(const WCHAR *);
IMP void  *API GetProcAddress(HANDLE, const char *);
IMP DWORD  API GetSystemDirectoryW(WCHAR *, DWORD);
IMP void   API SetLastError(DWORD);
IMP BOOL   API DisableThreadLibraryCalls(HANDLE);

/* Functions passed straight through. */
#define FORWARDS(F) F(Free) F(GetAssociatedInterface) F(GetDescriptor) F(QueryInterfaceSettings) \
  F(QueryDeviceInformation) F(SetCurrentAlternateSetting) F(GetCurrentAlternateSetting) F(QueryPipe) \
  F(GetPipePolicy) F(WritePipe) F(ControlTransfer) F(ResetPipe) F(AbortPipe) F(FlushPipe) \
  F(SetPowerPolicy) F(GetPowerPolicy) F(GetOverlappedResult)

#define DECLARE(n) void *real_##n;
FORWARDS(DECLARE)
#define JUMP(n) __declspec(naked) void WinUsb_##n(void) { __asm__("jmp *_real_" #n); }
FORWARDS(JUMP)

static BOOL (API *real_Initialize)(HANDLE, HANDLE *);
static BOOL (API *real_SetPipePolicy)(HANDLE, BYTE, DWORD, DWORD, void *);
static BOOL (API *real_ReadPipe)(HANDLE, BYTE, BYTE *, DWORD, DWORD *, void *);

/* The interface and pipe Studio has just prepared for its extra read. */
static HANDLE volatile drain_interface;
static BYTE volatile drain_pipe;

static BOOL load(void) {
  static const WCHAR name[] = {'\\','w','i','n','u','s','b','.','d','l','l',0};
  WCHAR path[300];
  DWORD n = GetSystemDirectoryW(path, 260), i;
  HANDLE m;
  if (!n || n >= 260) return 0;
  for (i = 0; i < sizeof name / sizeof *name; i++) path[n + i] = name[i];
  if (!(m = LoadLibraryW(path))) return 0;
#define FIND(n) if (!(real_##n = GetProcAddress(m, "WinUsb_" #n))) return 0;
  FORWARDS(FIND)
  if (!(real_SetPipePolicy = GetProcAddress(m, "WinUsb_SetPipePolicy"))) return 0;
  if (!(real_ReadPipe = GetProcAddress(m, "WinUsb_ReadPipe"))) return 0;
  real_Initialize = GetProcAddress(m, "WinUsb_Initialize"); /* last: marks loading as complete */
  return real_Initialize != 0;
}

/* Every other function needs the handle this one returns, so load here. */
BOOL API WinUsb_Initialize(HANDLE device, HANDLE *out) {
  if (!real_Initialize && !load()) { SetLastError(ERROR_MOD_NOT_FOUND); return 0; }
  return real_Initialize(device, out);
}

BOOL API WinUsb_SetPipePolicy(HANDLE h, BYTE pipe, DWORD policy, DWORD len, void *value) {
  if (policy == PIPE_TRANSFER_TIMEOUT && (pipe & 0x80) && len == 4 && value) {
    if (*(DWORD *)value == 200) { drain_pipe = pipe; drain_interface = h; }
    else if (drain_interface == h) drain_interface = 0;
  }
  return real_SetPipePolicy(h, pipe, policy, len, value);
}

BOOL API WinUsb_ReadPipe(HANDLE h, BYTE pipe, BYTE *buf, DWORD len, DWORD *got, void *overlapped) {
  if (len == 1 && !overlapped && h && h == drain_interface && pipe == drain_pipe) {
    if (got) *got = 0;
    SetLastError(ERROR_SEM_TIMEOUT); /* what Studio would have seen after 200 ms */
    return 0;
  }
  return real_ReadPipe(h, pipe, buf, len, got, overlapped);
}

BOOL API DllMain(HANDLE module, DWORD reason, void *reserved) {
  if (reason == 1) DisableThreadLibraryCalls(module);
  return 1;
}
