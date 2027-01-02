# web

The web client supports plain HTTP through `web.http`
and encrypted connections through `web.https`. Use `web.http_at(host, port)`
for a custom HTTP port. `web.http(host)` uses port 80. Use `web.client_from_origin`
for an origin that includes its scheme and optional port. Pass query values
as the optional second argument to `get`. Use `send_bytes` for binary data and `post_form` for multipart
uploads. Check `web.is_timeout` when handling a failed request.
For HTTPS text replies, the client joins the body bytes before checking UTF-8.
A chunk can split a letter. Invalid text returns an error.
The response parser joins repeated `Vary` fields in their original order.
Clients and server requests use `web.Method` for HTTP verbs. Use
`get_json` to decode a response, `send_json` to encode a request and
decode its response, and `write_json` to allow an empty success body.
These helpers check the HTTP status before decoding a success response.
Use `Request.decode` to decode a JSON body on the server.

`web.Session` keeps cookies by origin and path. Its GET redirect handler
starts with fresh headers on another origin and refuses a downgrade to HTTP.
An HTTPS response lists every `Set-Cookie` line in `cookies`, and `headers`
keeps the first one.
Set `certificate_name` when connecting to an address by IP with a certificate
for a DNS name. Certificate and hostname checks stay enabled.

## WebSockets

Open a WebSocket with `client.websocket(path).await?`. On a shared listener,
pass a `web.WebSocketRoute` to `web.serve_routes`. Give the route a request
matcher, a socket handler and a connection limit. Open sockets use their
own slots, leaving the HTTP workers available. The first frame can arrive
with the upgrade request.
For servers that manage their own streams, use `web.accept_websocket(stream,
head)?` after reading the request headers.
`socket.poll(seconds)?` blocks and can return `Idle` when its wait expires.
Use `socket.next.await?` to wait asynchronously for the next `WsMessage`.
Use `result = socket.next` as a `select` arm alongside a channel receive
or a timer. In the socket arm, `result!?` unwraps the selected result.
If another arm wins, the next read resumes from the bytes
already received, including partial frames and fragmented messages.
Handle `Closed` when the peer sends a close frame.
The [WebSocket tests](tests/websocket/main.hl) cover plain
and secure connections.

Set `HttpsClient.unix_socket` on an HTTP client to use a filesystem socket.
Use `JsonRpcSocket` for JSON-RPC requests and notifications over a
WebSocket, and `EventStreamDecoder.push` to read complete events from
chunks of a server-sent event stream.

## Typed HTTP endpoints

Declare each endpoint in a package that the client and server both import.
`Endpoint<In, Out>` holds an HTTP method and a path. Its type arguments
describe the JSON request and response bodies.

```hilen
import web { Endpoint Method }

FriendRequest { email: Text }
Friends { names: [Text] }

ASK_FRIEND = Endpoint<FriendRequest, Friends> {
    method: Method.Post
    path: "/api/friends/request"
}
```

Export the endpoint and its body types from the shared package.
`client.call(ASK_FRIEND, FriendRequest { email: email }).await?` sends JSON
and gives a `Friends` value. The call uses the client's `json_error`
handler for unsuccessful HTTP responses. Use `web.Empty` as either type
argument when there is no body. For an endpoint with no input, use
`client.call(ENDPOINT).await?` or pass the typed path as the second argument.
Calls with an explicit `web.Empty {}` also work. A successful endpoint with
no output answers with an empty 204 response. A successful endpoint with
output answers with JSON and status 200.

Use `web.PublicRouter {}` for a service without caller lookup.
`router.on(ASK_FRIEND, ask_friend)?` registers a handler that takes a
`FriendRequest` and returns `Result<Friends, web.Failure>`.

For caller lookup, create a router with `web.Router<Caller> { caller: identify }`.
`identify` takes a `web.Request` and returns
`Result<Caller, web.Failure>`. Register a typed handler with
`router.on(ASK_FRIEND, ask_friend)?`. The compiler checks that
`ask_friend` takes a `Caller` and a `FriendRequest` and returns
`Result<Friends, web.Failure>`. The router matches the path pattern and
method, then calls `identify` once. If caller lookup succeeds, the router
checks the content type for a JSON input, decodes path values, and
decodes the JSON body in that order. Then it calls the handler.

Use the third type argument of `Endpoint` for named path segments.
It is a struct with one field for each name in the path.

```hilen
ListPath { id: I64 }

LIST_MEMBERS = Endpoint<web.Empty, Friends, ListPath> {
    method: Method.Get
    path: "/api/lists/:id/members"
}
```

Export `ListPath` with the endpoint. Call
`client.call(LIST_MEMBERS, ListPath { id: 42 }).await?`.
Register it with `router.on_empty(LIST_MEMBERS, list_members)?`. With
`PublicRouter`, the handler takes just a `ListPath`. For an endpoint with
no input and no named segments, the handler takes no arguments.
`on` passes the input followed by the path value when present.
With `Router<Caller>`, both registration methods pass the caller first.
The compiler checks the path type at the call and at handler registration,
along with the body types.

A path field can be `Text`, a whole number, or a type with
`serialize -> Text` and `static deserialize(value: Text) -> Result<Self>`
methods. For example, `db.Uuid` has these methods. The client
percent-encodes each nonempty field value as one segment. The server
decodes the segment before converting it to the field type. After caller
lookup, an invalid segment answers with a 404 `web.Problem`. Set
`invalid_path: web.Failure.Public(400 "invalid list")` on the endpoint to
change the response when a decoded value cannot convert to the field type.

Names in the path text are checked at router registration and on the
client's first use of that path and field layout. Registration and calls
return a text error for missing, unknown or repeated fields. Field order
in the struct can differ from segment order in the path.
An endpoint without named segments omits the third type argument.

Return `Err(web.Failure.Public(403 "forbidden"))` to send a status and a
message in a `web.Problem`. A `?` on a text error wraps it in
`web.Failure.Inner`. The router writes that text to standard error and sends
a 500 problem with the message `internal error`.

Use `router.plain(method, path, handler)` for a function from
`web.Request` to `Result<web.Response>`. Plain routes skip caller lookup.
Use `router.plain_params(method, "/invite/:code", handler)` to also pass
a map of decoded values. The handler takes the request and a
`[Text: Text]` with the value at `params["code"]`.
Use `router.plain_prefix("/auth/", handler)` to pass every request
whose path starts with `/auth/` to a request-only handler. A prefix
matches any method. The first matching registration handles the request.
An unknown path gives 404. A matching path with no matching method gives
405.

An endpoint with a JSON input gives 415 when the content type differs
from `application/json` and 422 when the body cannot decode to its
input type. The 422 response includes the request method, path, and JSON
decoder error in its `error` field.

Use `web.serve_router(listener, router).await?` to serve either router over
plain HTTP with one worker. Pass `web.ServeOptions { workers: 4 }` as the
third argument to change the worker count. Set `tls: Some(config)` for TLS
and `websocket: Some(route)` for a WebSocket route on the same listener.
Use `web.serve_routes` when you supply the HTTP handler as a callback.

The portable release uses `crypto` 1.1.6 and `tls` 1.2.6. Use the same versions when an application also imports them directly.

## Serve a page

Return `web.html(status, body)` for
an HTML page or `web.text(status, body)` for plain text. Both use UTF-8.
Use `web.reply` for JSON.
Escape text before inserting it into HTML with `html.escape_text`.

Use `web.static("public", request.path)` to serve files from a dedicated
public folder. A trailing slash selects `index.html`. Missing files, hidden
path components and paths outside the folder return 404. The helper reads
the whole file into memory. For large files use `HttpStream.send_file`.

## Downloads

Use `download_bytes` to read a response into memory. Use `FileDownload`
to write the response to a file. Both accept a list of request headers.
See the [binary download test](download_test.hl).

Run `make test` with `tooling`, `crypto` and `db` beside this checkout.
The endpoint tests use the database package prepared in `target/release-db`
so its crypto version matches the web client.
