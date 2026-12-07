'use client';

import { useId, useState, type ReactNode } from 'react';

export function FaqItem({ question, children }: { question: string; children: ReactNode }) {
  const [open, setOpen] = useState(false);
  const answerId = useId();

  return (
    <div className="faq-item" data-open={open}>
      <button type="button" className="faq-question" aria-expanded={open} aria-controls={answerId} onClick={() => setOpen(!open)}>
        <span className="faq-chevron" aria-hidden="true" />{question}
      </button>
      <div className="faq-answer" id={answerId} inert={!open}><div><p>{children}</p></div></div>
    </div>
  );
}
