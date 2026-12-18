document.querySelectorAll('a.mail').forEach(function (a) {
  var m = a.dataset.m.split('').reverse().join('');
  a.href = 'mailto:' + m;
  a.textContent = m;
});
