# Changelog

What changed in each release, in plain words. The newest version goes on top
as `## x.y.z`; the release pipeline publishes that section as the release
notes and shows it in the counter's App updates screen.

## 0.1.5

**Orders**
- An order is now created only when the first KOT is sent. Adding items and
  then backing out no longer leaves a voided order or uses up an order number.
- Leaving an order with unsent items asks "Discard changes?".

**Staff and sign-in**
- Staff can be deleted from Back Office.
- Several staff can share the same PIN; the counter asks "Who are you?".
- PINs can be typed on a keyboard (digits, Backspace, Enter).

**Menu**
- Menu management has an "All items" view with search, stock and veg filters.
- Items switched off at the counter now grey out on waiters' phones straight
  away.

**Reports**
- New Items report: portions sold, sales, share and cancellations for every
  dish, searchable and sortable.
- New Days report, order-type and staff filters, and CSV export.

**Look**
- The DishBoard logo replaces the knife-and-fork icon in the counter.

## 0.1.4

- DishBoard icon, name and publisher on the Windows counter and installer.
