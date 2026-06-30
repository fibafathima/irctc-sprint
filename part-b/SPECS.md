# Part B - Feature Specifications

## Overview
Part B converts the six pain points from Part A into a practical product and engineering roadmap for a more reliable IRCTC booking experience.

## Priority Themes
1. Make booking resilient under peak load
2. Preserve user progress across retries and interruptions
3. Reduce ambiguity during payment and seat selection
4. Restore trust through feedback and recovery flows

---

## Feature 1: Tatkal Booking Queue + Recovery UI

### Problem addressed
Tatkal booking failures at 10:00 AM are caused by server overload, frozen pages, and no indication of whether the request is queued, progressing, or failed.

### Goal
Convert the current crash-prone experience into a controlled, transparent booking flow that protects users from duplicate submissions and lost progress.

### User story
As a Tatkal user, I want to see a clear queue status and recovery path during peak booking windows so I can understand whether my request is progressing and avoid repeated retries.

### Core experience
- Show a live queue state before the booking request is accepted
- Display estimated wait time, current position, and retry-safe status
- Prevent duplicate clicks by locking the submission button once a request is in progress
- Offer a recovery CTA if the session drops or the payment page times out

### Functional requirements
- Add a virtual waiting room or request queue for Tatkal booking requests
- Expose a progress bar and queue position in the UI at the booking confirmation step
- Use server-side idempotency keys so repeated requests do not create duplicate bookings or seat holds
- Surface a clear recovery banner if the session expires mid-booking
- Log each state transition: queued, processing, held, payment pending, success, failed

### Non-functional requirements
- Handle peak concurrency without server-side crash loops
- Keep the booking screen responsive in under 2 seconds for state updates
- Ensure queue state is visible even when the network is unstable

### Wireframe intent
The booking screen should show a persistent progress card with three states: Queueing, Processing, and Payment Pending.

### Acceptance criteria
- A user sees a queue position instead of a frozen spinner when server capacity is low
- Repeated clicks do not create duplicate requests
- The user can resume the booking flow after a dropped session

---

## Feature 2: Reliable Search Filters and Live Availability

### Problem addressed
Search filters reset, show stale results, and do not consistently reflect live seat availability.

### Goal
Create a trustworthy search experience where the selected filters remain stable and the results reflect the latest availability data.

### User story
As a traveler, I want my search filters to stay applied and reflect real availability so I can find the right train without redoing the search.

### Functional requirements
- Persist filter state in the URL and browser state
- Preserve selected filters when the availability view refreshes
- Show a clear “refreshing availability” state instead of silently replacing the result set
- Mark trains as “available”, “waitlisted”, or “not available” using a consistent legend
- Prevent stale results from appearing after the user navigates back

### UX requirements
- Display a small “results updated” badge after live availability refresh
- Keep the filter panel sticky on desktop and easy to reach on mobile
- Avoid accidental filter resets on route changes

### Acceptance criteria
- Filters persist after refreshing the search page
- The results list clearly reflects the selected class/quota filters
- The user can see when availability data has been refreshed

---

## Feature 3: Persistent Seat and Berth Selection

### Problem addressed
Seat and berth preferences are lost when the user moves between screens or re-renders the seat map.

### Goal
Make berth selection durable and transparent so families and special-needs passengers can confidently choose the right seat.

### User story
As a family traveler, I want my chosen lower berth or preferred seat to stay selected through the booking flow so I do not lose my preference or get assigned the wrong berth.

### Functional requirements
- Store selected berth preferences in a durable booking state object
- Rehydrate the selected seat when the user returns to the seat map or passenger form
- Show a clear confirmation that the berth choice has been saved
- Prevent auto-assignment from overriding a selected berth unless the user explicitly changes it
- Support accessible messaging for elderly, pregnant, and disabled travelers

### Engineering notes
- Use a server-backed draft booking state for multi-step flows
- Ensure mobile and desktop use the same state model
- Add explicit validation before final confirmation

### Acceptance criteria
- A selected lower berth remains visible after navigation to the passenger details step
- The system warns the user if a selected seat becomes unavailable
- The final booking review shows the saved berth selection

---

## Feature 4: Checkout Recovery and Payment Resilience

### Problem addressed
Users lose progress during session timeouts and encounter false payment failures due to payment polling or app-switch interruptions.

### Goal
Create a resilient checkout experience that can recover from timeouts, mobile interruptions, and uncertain payment states.

### User story
As a user paying via UPI, I want the app to clearly tell me whether my payment is pending, successful, or failed so I do not lose trust or money.

### Functional requirements
- Add a pending-payment status screen with retry and resume actions
- Use a recovery token or booking reference that survives browser reloads and app switches
- Poll payment status using a resilient backend sync process rather than relying only on a single frontend timeout
- Send a webhook or status update after payment confirmation
- Allow the user to resume the same booking instead of starting over from scratch

### UX requirements
- Show “Payment is being verified” instead of a frozen spinner
- Provide a “Resume booking” button after app switching or login expiry
- Show the final outcome clearly: booked, pending, failed, or refunded

### Acceptance criteria
- A user can safely resume a booking after re-opening the browser
- The system does not falsely show failure when payment is actually successful
- The user sees a clear explanation if the payment attempt is still being verified

---

## Release Plan
### Phase 1 - Foundation
- Queue visibility and idempotency
- Session timeout warning and resume flow

### Phase 2 - Trust and Reliability
- Filter state persistence
- Seat selection durability

### Phase 3 - Intelligent Recovery
- Payment recovery and predictive retry hints
- Mobile-safe continuation for interrupted checkouts
