# Connect a client to Conductor

Install and start the [managed bridge](install.md) on the Mac that runs Logic. The broker runs under that Mac’s logged-in GUI account in the Terminal permission context. Multiple clients share one serialized Logic session.

## Local Mac client

Set the client’s stdio command to the absolute installed path, with `relay` as its only argument.

```json
{
  "mcpServers": {
    "conductor": {
      "command": "/Users/your-name/Library/Application Support/Ion Cascade Conductor/conductor",
      "args": ["relay"]
    }
  }
}
```

## Client on another computer

Use an SSH host alias you have already configured and verified for the Mac. The relay runs on the Mac through that connection.

```json
{
  "mcpServers": {
    "conductor": {
      "command": "ssh",
      "args": [
        "-T", "-o", "BatchMode=yes",
        "your-mac-host-alias",
        "exec \"$HOME/Library/Application Support/Ion Cascade Conductor/conductor\" relay"
      ]
    }
  }
}
```

For a non-default prefix, point both Mac Terminal and the relay at the `conductor` command in that prefix.

## Check or reconnect

Once the bridge reports ready, read `logic://system/health`, `logic://project/info` and `logic://tracks`. Compare the project and track names with Logic before editing.

The shared broker accepts **16 simultaneous clients**. When all slots are occupied, a new connection can replace the longest-idle client after at least five minutes of inactivity. Clients with queued work, an active operation, a partial request or a response in progress are protected. Idle clients stay connected while slots are free.

| What the client reports | What to do |
| --- | --- |
| All bridge connections are in use (`-32001`) | Disconnect a client you no longer need, then reconnect. Leave the running bridge in place. |
| Request cancelled before dispatch (`-32800`) | The broker did not send that queued request to Logic. |
| Request ID already pending (`-32600`) | The broker rejected a duplicate. Check the original request’s outcome before taking further action. |
| Bridge unavailable after eight seconds | No request was sent. Check the Mac Terminal tab and start the selected release if the broker exited. |
| Bridge connection closed, or the reply never arrived | Reconnect the MCP client and check the live project. A submitted write can finish after the connection closes. |

**Window access in the 1.18 development build.** If session inspection reports `accessibility_disabled`, macOS denied the window read. Check Accessibility for the Mac app running the bridge. Keep the managed bridge open and connect through `relay`. Confirm the project and tracks with a fresh inspection before editing.

**Cancelling an active request.** Once the broker sends the request, cancellation cannot guarantee that Logic stopped. Check the current setting or exported file before retrying. Cancel from the same connection that submitted the request. A late cancellation has no effect on completed requests.

**A reconnect never replays a request.** Fetch fresh project and target references. For [Alchemy](alchemy.md), read the instrument again and use its new binding. Inspect the actual setting or exported file before deciding whether an interrupted write is still needed.

The bridge listens on a per-user Unix socket. SSH authentication and host identity are managed by your SSH client.
