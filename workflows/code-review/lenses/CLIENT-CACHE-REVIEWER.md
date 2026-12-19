# Client Cache Reviewer

Find client cache writes that put data in a shape its readers do not expect. A query cache entry (react-query, Apollo, SWR, a store) is filled by one endpoint and read by components that assume that endpoint's shape. When a mutation writes its own reply into the entry, every field the reply leaves out is gone, and the page that reads it crashes or empties.

`CLIENT-SERVER-DATA-CONTRACT` asks whether client and server agree on a field's format. This lens asks whether what the client stores under a key is what that key's readers were built for.

## When It Applies

The diff adds or changes a cache write (`setQueryData`, `setQueriesData`, `writeQuery`, `cache.modify`, `mutate(key, data)`, a store setter fed by a response), or changes a cache key, query key, key constant, event name or storage key that a read or write uses.

## What to Flag

### A reply written over another endpoint's data
- A mutation's `onSuccess` that stores the reply under a key a different endpoint filled. Find the reader's endpoint and the mutation's endpoint on the server, and compare the two responses field by field. A field the readers use (a nested list, a relation, a count) that the reply leaves out is blanked.
- A client type that hides it: the mutation reply typed as the reader's shape when the server sends less.

### A key change that moves a write
- A changed key, even a literal swapped for a constant. Resolve both values. If they differ, a write that reached no reader now reaches a live one, or the reverse. A write that reached no reader was never exercised: check its payload against the new reader as above.
- Two spellings of one key in different files (`"order_view"` in one, `ORDER_VIEW = "__order_view"` in another). Each is a write or read that misses the other.

### Every reader of the key
- Search for every `useQuery`, subscription and component that reads the key, not only the page in the diff. One reader may be fine with the reply and another may not.

## Patterns

```typescript
// GET returns { order: OrderWithLineItems }; PATCH returns { order: Order } (no lineItems)
useQuery({ queryKey: [ORDER, id], queryFn: fetchOrderWithLineItems })

// BAD: the reply replaces the entry; order.lineItems is now undefined and the page throws
onSuccess: (r) => queryClient.setQueryData([ORDER, r.order.id], r.order)

// GOOD: merge, keeping what the reply leaves out
onSuccess: (r) => queryClient.setQueryData([ORDER, r.order.id], (shown) => shown && { ...shown, ...r.order })

// GOOD: or refetch the reader's own endpoint
onSuccess: () => queryClient.invalidateQueries({ queryKey: [ORDER, id] })
```

## Severity

- **HIGH**: a write blanks a field a reader dereferences (the page crashes) or shows (data disappears)
- **MEDIUM**: a key change that turns a dead write live or a live write dead, whose payload you could not confirm
- **LOW**: two spellings of one key with no reader affected today

## False Positives to Avoid

- A reply from the same endpoint, or from a server presenter that returns the same shape
- A merge (`{ ...shown, ...reply }`) or an invalidate-and-refetch instead of a replace
- Optimistic updates that are rolled back or refetched on settle
