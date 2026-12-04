// Upcoming Events: drop an event once its last day has passed, in the
// visitor's own time zone, so a finished event leaves the list on its own
// instead of waiting for someone to delete it in /admin.
//
// The built page still lists every event (the build stays independent of the
// clock it ran at); this runs in the browser. Each .event-item carries
// data-event-end="YYYY-MM-DD" (its end date, or its start date when it has
// none). ISO dates compare correctly as strings. When every event has passed,
// the whole section and its nav pill go too, so the page never shows an empty
// "Where to Find Her Next" heading.
(function (root) {
  'use strict';

  function isoDate(d) {
    var m = d.getMonth() + 1;
    var day = d.getDate();
    return d.getFullYear() + '-' + (m < 10 ? '0' : '') + m + '-' + (day < 10 ? '0' : '') + day;
  }

  function hidePastEvents(doc, today) {
    var section = doc.getElementById('events');
    if (!section) { return 0; }
    var items = section.querySelectorAll('.event-item[data-event-end]');
    var left = 0;
    for (var i = 0; i < items.length; i++) {
      var end = items[i].getAttribute('data-event-end') || '';
      if (/^\d{4}-\d{2}-\d{2}$/.test(end) && end < today) {
        items[i].hidden = true;
      } else {
        left++;
      }
    }
    if (items.length > 0 && left === 0) {
      section.hidden = true;
      // Both section navs: the intro's list (hide the <li>, so no empty
      // bullet is left) and the reading bar's row of links.
      var pills = doc.querySelectorAll('.intro-nav a[href="#events"], .rh-nav a[href="#events"]');
      for (var j = 0; j < pills.length; j++) {
        var li = pills[j].parentNode;
        (li && li.tagName === 'LI' ? li : pills[j]).hidden = true;
      }
    }
    return left;
  }

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = { hidePastEvents: hidePastEvents, isoDate: isoDate };
  } else {
    hidePastEvents(root.document, isoDate(new Date()));
  }
})(this);
