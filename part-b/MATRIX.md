# Part B - Priority Matrix

## Priority Scoring
Each feature is scored on impact and effort to guide where the team should start.

| Feature | Problem Area | Impact | Effort | Priority | Why it matters |
|---|---|---:|---:|---|---|
| Tatkal Queue + Recovery UI | Tatkal crash / session loss | 5 | 4 | High | Prevents booking failure at the most critical time |
| Checkout Recovery & Payment Resilience | Payment timeout / session expiry | 5 | 3 | High | Protects money, trust, and completion rate |
| Persistent Seat & Berth Selection | Seat reset / berth mismatch | 4 | 2 | High | Directly improves family and special-needs travel comfort |
| Reliable Search Filters | Filter inconsistency | 3 | 2 | Medium-High | Improves everyday usability and reduces search friction |
| Search Intent Assistant | Filter and search friction | 3 | 4 | Medium | Useful but should follow the core reliability fixes |
| Tatkal Queue Advisor AI | Peak-load planning | 3 | 4 | Medium | Valuable, but depends on the core queue infrastructure |

## 2x2 Matrix

|  | Low Effort | High Effort |
|---|---|---|
| High Impact | Persistent Seat & Berth Selection, Reliable Search Filters | Tatkal Queue + Recovery UI, Checkout Recovery & Payment Resilience |
| Low Impact | Basic search assist hints | Advanced AI booking copilot |

## Recommended Roadmap
### Sprint 1
- Booking queue visibility
- Payment recovery and resume flow
- Session timeout warning

### Sprint 2
- Persistent seat and berth state
- Filter persistence and availability refresh indicators

### Sprint 3
- AI queue advisor
- Checkout copilot and smart search assistant

## Final Recommendation
The highest-value investment is to first fix the core booking reliability stack: queue visibility, session recovery, and payment certainty. These changes solve the most painful and frequent failures before layering on AI enhancements.
