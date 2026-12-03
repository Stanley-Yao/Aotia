'use client';

import { useEffect, useState } from 'react';

export default function OfferPrice() {
  const [price, setPrice] = useState('4.99');
  useEffect(() => {
    const update = () => setPrice(Date.now() < Date.parse('2026-12-08T00:00:00-08:00') ? '4.99' : '9.99');
    update();
    const timer = setInterval(update, 60000);
    return () => clearInterval(timer);
  }, []);
  return <>{price}</>;
}
