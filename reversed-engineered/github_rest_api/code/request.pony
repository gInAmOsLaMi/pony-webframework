"""
HTTP request infrastructure for the GitHub REST API.

This package provides the request actors and types for making HTTP requests
to the GitHub REST API.

- JSONRequester: sends GET, POST, or PATCH expecting JSON response
- LinkedJSONRequester: GET with JSON and Link header (pagination)
- NoContentRequester: PUT or DELETE expecting 204
- CheckRequester: GET with 204=true, 404=false

Every request sends X-GitHub-Api-Version: 2026-03-10.
"""