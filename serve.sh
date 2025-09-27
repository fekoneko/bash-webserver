#!/usr/bin/env bash
# shellcheck disable=SC2034 # disable unused variables warning

ADDRESS='0.0.0.0'
PORT='8080'

ERR_TRUNCATED_HEADERS=1
ERR_UNSUPPORTED_METHOD=2
ERR_UNSUPPORTED_VERSION=3

STATUS_100_CONTINUE='100 Continue';                           STATUS_101_SWITCHING_PROTOCOLS='101 Switching Protocols'
STATUS_102_PROCESSING='102 Processing';                       STATUS_103_EARLY_HINTS='103 Early Hints'

STATUS_200_OK='200 OK';                                       STATUS_201_CREATED='201 Created'
STATUS_202_ACCEPTED='202 Accepted';                           STATUS_203_NON_AUTHORITATIVE_INFO='203 Non-Authoritative Information'
STATUS_204_NO_CONTENT='204 No Content';                       STATUS_205_RESET_CONTENT='205 Reset Content'
STATUS_206_PARTIAL_CONTENT='206 Partial Content';             STATUS_207_MULTI_STATUS='207 Multi-Status'
STATUS_208_ALREADY_REPORTED='208 Already Reported';           STATUS_226_IM_USED='226 IM Used'

STATUS_300_MULTIPLE_CHOICES='300 Multiple Choices';           STATUS_301_MOVED_PERMANENTLY='301 Moved Permanently'
STATUS_302_FOUND='302 Found';                                 STATUS_303_SEE_OTHER='303 See Other'
STATUS_304_NOT_MODIFIED='304 Not Modified';                   STATUS_307_TEMPORARY_REDIRECT='307 Temporary Redirect'
STATUS_308_PERMANENT_REDIRECT='308 Permanent Redirect';

STATUS_400_BAD_REQUEST='400 Bad Request';                     STATUS_401_UNAUTHORIZED='401 Unauthorized'
STATUS_402_PAYMENT_REQUIRED='402 Payment Required';           STATUS_403_FORBIDDEN='403 Forbidden'
STATUS_404_NOT_FOUND='404 Not Found';                         STATUS_405_METHOD_NOT_ALLOWED='405 Method Not Allowed'
STATUS_406_NOT_ACCEPTABLE='406 Not Acceptable';               STATUS_407_PROXY_AUTH_REQUIRED='407 Proxy Authentication Required'
STATUS_408_REQUEST_TIMEOUT='408 Request Timeout';             STATUS_409_CONFLICT='409 Conflict'
STATUS_410_GONE='410 Gone';                                   STATUS_411_LENGTH_REQUIRED='411 Length Required'
STATUS_412_PRECONDITION_FAILED='412 Precondition Failed';     STATUS_413_CONTENT_TOO_LARGE='413 Content Too Large'
STATUS_414_URI_TOO_LONG='414 URI Too Long';                   STATUS_415_UNSUPPORTED_MEDIA_TYPE='415 Unsupported Media Type'
STATUS_416_RANGE_NOT_SATISFIABLE='416 Range Not Satisfiable'; STATUS_417_EXPECTATION_FAILED='417 Expectation Failed'
STATUS_418_IM_A_TEAPOT="418 I'm a teapot";                    STATUS_421_MISDIRECTED_REQUEST='421 Misdirected Request'
STATUS_422_UNPROCESSABLE_CONTENT='422 Unprocessable Content'; STATUS_423_LOCKED='423 Locked'
STATUS_424_FAILED_DEPENDENCY='424 Failed Dependency';         STATUS_425_TOO_EARLY='425 Too Early'
STATUS_426_UPGRADE_REQUIRED='426 Upgrade Required';           STATUS_428_PRECONDITION_REQUIRED='428 Precondition Required'
STATUS_429_TOO_MANY_REQUESTS='429 Too Many Requests';         STATUS_431_HEADER_TOO_LARGE='431 Request Header Fields Too Large'
STATUS_451_UNAVAILABLE_LEGAL_REASONS='451 Unavailable For Legal Reasons'

STATUS_500_INTERNAL_SERVER_ERROR='500 Internal Server Error'; STATUS_501_NOT_IMPLEMENTED='501 Not Implemented'
STATUS_502_BAD_GATEWAY='502 Bad Gateway';                     STATUS_503_SERVICE_UNAVAILABLE='503 Service Unavailable'
STATUS_504_GATEWAY_TIMEOUT='504 Gateway Timeout';             STATUS_505_VERSION_NOT_SUPPORTED='505 HTTP Version Not Supported'
STATUS_506_VARIANT_NEGOTIATES='506 Variant Also Negotiates';  STATUS_507_INSUFFICIENT_STORAGE='507 Insufficient Storage'
STATUS_508_LOOP_DETECTED='508 Loop Detected';                 STATUS_510_NOT_EXTENDED='510 Not Extended'
STATUS_511_NETWORK_AUTH_REQUIRED='511 Network Authentication Required'

# Enable socket listening feature
enable accept

# Usage: info <message>
info() { echo "[INFO] $1"; }

# Usage: error <message>
error() { echo "[ERROR] $1" >&2; }

# Read and validate request information and headers from socket.
# Usage: read_request_headers <socket> <method_var> <path_var> <version_var> <headers_var>
# Errors: ERR_TRUNCATED_HEADERS, ERR_UNSUPPORTED_METHOD, ERR_UNSUPPORTED_VERSION
read_request_headers() {
    local socket="$1"
    declare -n method_ref="$2"
    declare -n path_ref="$3"
    declare -n version_ref="$4"
    declare -n headers_ref="$5"

    # TODO: timeout with error

    local line state='info'
    while read -ru "$socket" line; do
        # Remove trailing \r, which should be at the end of every line
        line=${line%$'\r'}

        # Check for the end of headers
        [[ -z $line ]] && return

        # Read request information
        if [[ $state == 'info' ]]; then
            IFS=' ' read -r method_ref path_ref version_ref <<< "$line"

            # Check for unsupported or malformed method
            [[ $method_ref != 'GET' ]] && return $ERR_UNSUPPORTED_METHOD

            # TODO: Validate and decode path

            # Check for unsupported or malformed HTTP version
            [[ $version_ref != 'HTTP/1.1' ]] && return $ERR_UNSUPPORTED_VERSION
            # TODO: support more HTTP versions

            # Done. Parse headers for the next line
            state='headers'

        # Read headers
        elif [[ $state == 'headers' ]]; then
            local name value
            IFS=':' read -r name value <<< "$line"
            headers_ref["$name"]="${value# *}"
            # TODO: normalize header names
        fi
    done

    # Read failed before the end of headers
    return $ERR_TRUNCATED_HEADERS
}

# Format and send a response to socket.
# Usage: format_response <socket> <status> [<headers_var>] <&<body_fd>
send_response() {
    local socket="$1"
    local status="$2"

    # shellcheck disable=SC2178 # headers_ref is a nameref, not a string nor an array
    if [[ -n "$3" ]]
        then declare -n headers_ref="$3"
        else declare -A headers_ref
    fi

    # TODO: timeout with error

    # Send HTTP version and response status
    printf '%s %s\r\n' 'HTTP/1.1' "$status" >&"$socket"

    # Send headers if available
    for name in "${!headers_ref[@]}"; do
        value="${headers_ref["$name"]}"
        printf '%s: %s\r\n' "$name" "$value" >&"$socket"
    done

    # Send empty line and response body
    printf '\r\n' >&"$socket"
    echo -n >&"$socket"
}

# Handle accepted connection. Handles logging by itself.
# Usage: handle_connection <socket> <client_ip>
handle_connection() {
    local socket="$1"
    local client_ip="$2"

    # Parse request header
    local method path version
    declare -A headers
    read_request_headers "$socket" method path version headers

    # Handle request headers errors
    case $? in
        "$ERR_TRUNCATED_HEADERS")
            error "$client_ip: truncated headers";
            send_response "$socket" "$STATUS_400_BAD_REQUEST" < /dev/null
            return;;
        "$ERR_UNSUPPORTED_METHOD")
            error "$client_ip: unsupported or malformed method: $method";
            send_response "$socket" "$STATUS_405_METHOD_NOT_ALLOWED" < /dev/null
            return;;
        "$ERR_UNSUPPORTED_VERSION")
            error "$client_ip: unsupported or malformed http version: $version";
            send_response "$socket" "$STATUS_505_VERSION_NOT_SUPPORTED" < /dev/null
            return;;
    esac

    info "$client_ip: processing $method request"

    # TODO: respond
    send_response "$socket" "$STATUS_200_OK" < /dev/null
}

main() {
    while :; do
        # Accept client connection
        # TODO: cound we serve multiple clients in parallel?
        local socket client_ip
        accept -v socket -r client_ip -b "$ADDRESS" "$PORT"
        info "accept connection: $client_ip"

        # Read the request and respond to the client
        handle_connection "$socket" "$client_ip"

        # Close the socket
        exec {socket}>&-
    done
}

main "$@"
