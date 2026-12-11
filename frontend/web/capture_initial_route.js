(() => {
  const fragment = window.location.hash;
  const route = fragment.startsWith('#/') ? fragment.slice(1) : '';
  if (route === '/password-reset' || route.startsWith('/password-reset?')) {
    document.documentElement.setAttribute(
      'data-madabank-initial-route',
      route,
    );
  }
})();
