# Scaling Posted Jobs

## Flutter now

The public Job Board and the Posted tab under My Jobs share one scrolling viewport with a lazy sliver list. Flutter mounts cards around the viewport, including a small scroll cache, and releases offscreen cards. Cover loading and card layout follow that boundary.

The auto-disposed Riverpod query fetches one snapshot per active set of filters. Its preparation step keeps the first record for each job ID and sorts by creation time descending, then ID ascending. Oldest first walks the sorted list backward, so both date and tie-break order reverse. Switching order does not issue an API request. Job search and filters run on the server on explicit submission. The category filter uses the shared searchable picker and builds category rows on demand. The current category API still supplies the full category list. Changing filters or order returns the viewport to the start.

For n returned rows, snapshot preparation costs O(n log n) time and O(n) memory. Card construction depends on the viewport rather than n. The existing endpoints still return all matching rows, so response size, decoding and snapshot memory grow with the result set.

## Backend migration

1. **Bound the public and private listing endpoints.** Introduce versioned responses containing lightweight job summaries and an opaque next cursor. Enforce limits such as 24 by default and 50 maximum. Return a short excerpt, thumbnail URL and explicit job location in the summary. Keep full descriptions and bid details on their existing detail endpoints.
2. **Sort and seek on the server.** For Most recent, order by creation time descending and unique ID ascending. Seek where the date is older than the cursor date or where dates match and the ID is greater. Reverse both directions for Oldest first. Bind cursors to sort, filter and authenticated scope, and use a stable snapshot boundary if browsing must exclude newly inserted records. Apply open-status and ownership constraints before pagination.
3. **Batch bid counts.** Both current list methods query the count once per row. Select the page of job IDs first, then count bids for those IDs with one grouped query, or use a maintained counter. Preserve the existing count semantics and test concurrent writes. Join only the fields used by the summary.
4. **Index the actual query paths.** Evaluate a partial ordering index for open jobs, a category plus ordering index for category filters, and an owner plus ordering index for My Jobs. Match text indexes to the chosen search operator. Current location filters match substrings in the description and poster profile. Migrate to indexed job location IDs once available, with explicit handling for older listings.
5. **Connect Flutter to the versioned API.** Reset cursors on sort and filter changes and fetch the next page near the end of the viewport. Bound retained pages. Deduplicate IDs across pages. Keep existing cards visible on a failed next-page request and retry only that page.

## Capacity checks

Seed staging with a million jobs, skewed category and location sizes, repeated timestamps and mixed states. Measure query count, rows scanned, response bytes and p95 latency for both feeds, recent and oldest orders, keyword search and location filters. Verify private job isolation, stable traversal, and behavior while jobs are posted, cancelled or bid on. On a lower-end Android device, measure first content, scroll frame times and memory after sustained browsing.
