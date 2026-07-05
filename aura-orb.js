/*
 * <aura-orb> — Aurora identity orb for Aura
 * ------------------------------------------------------------------
 * A single self-contained custom element. No dependencies.
 * The entire orb is derived from ONE stored value per user: `hue`.
 *
 *   <aura-orb hue="18" initials="M" size="44"></aura-orb>
 *   <aura-orb hue="248" value="812" size="104" animate></aura-orb>
 *   <aura-orb hue="18" shape="fill"></aura-orb>   // fills its box (profile bg)
 *
 * Attributes (all reactive):
 *   hue       0–360   user's chosen color (required for identity)
 *   initials  string  1–2 letters, shown when no photo
 *   value     string  large number (e.g. aura score), overrides initials
 *   size      number  diameter in px (default 44); ignored when shape="fill"
 *   shape     "orb" | "fill"   circle (default) or fill parent as rounded bg
 *   animate   boolean slow living drift — use on hero orbs only
 */
(() => {
  const T = document.createElement('template');
  T.innerHTML = `
    <style>
      :host{
        display:inline-block; line-height:0;
        --_s: 44px;
        /* Tonal aurora: ONE hue, varied only through lightness + saturation.
           A whisper of warm/cool (+-6 deg max) gives depth without going rainbow. */
        --_l: hsl(calc(var(--h) - 4),  62%, 86%);      /* light bloom (top)   */
        --_a: hsl(calc(var(--h) + 3),  70%, 72%);      /* soft mid highlight  */
        --_m: hsl(var(--h),            66%, 56%);       /* body                */
        --_d: hsl(calc(var(--h) + 6),  64%, 34%);      /* deep base (bottom)  */
      }
      :host([shape="fill"]){ display:block; width:100%; height:100%; }

      .orb{
        position:relative; width:var(--_s); height:var(--_s);
        border-radius:50%; isolation:isolate; overflow:hidden;
        box-shadow:
          inset 0 -13px 30px rgba(40,28,48,.30),
          inset 0 11px 24px rgba(255,255,255,.42),
          0 8px 22px -8px hsla(var(--h),50%,45%,.42);
      }
      :host([shape="fill"]) .orb{
        width:100%; height:100%; border-radius:inherit;
        box-shadow:inset 0 -30px 70px rgba(40,28,48,.28), inset 0 20px 50px rgba(255,255,255,.30);
      }

      /* the aurora: a soft top-lit bloom falling to a deep base — all one hue */
      .field{position:absolute; inset:0;
        background:
          radial-gradient(58% 60% at 34% 26%, var(--_l), transparent 62%),
          radial-gradient(66% 68% at 62% 42%, var(--_a), transparent 60%),
          radial-gradient(90% 96% at 50% 116%, var(--_d), transparent 70%),
          radial-gradient(circle at 42% 34%, var(--_m), var(--_d) 96%),
          var(--_m);
      }
      :host([animate]) .field{ animation: drift 16s ease-in-out infinite alternate; }
      @keyframes drift{
        0%   { transform: scale(1.06) translate(0,0); }
        50%  { transform: scale(1.1)  translate(-2%, 1.5%); }
        100% { transform: scale(1.07) translate(1.5%, -1.5%); }
      }
      @media (prefers-reduced-motion: reduce){ :host([animate]) .field{ animation:none; } }

      /* soft specular so it reads as a sphere */
      .field::after{content:""; position:absolute; top:9%; left:17%;
        width:38%; height:28%; border-radius:50%;
        background:radial-gradient(circle at 42% 40%, rgba(255,255,255,.55), transparent 72%);}

      .label{position:absolute; inset:0; z-index:2;
        display:flex; align-items:center; justify-content:center;
        color:#fff; font-family:'Hanken Grotesk',system-ui,sans-serif; font-weight:800;
        letter-spacing:.01em; text-shadow:0 1px 5px rgba(50,35,55,.55);
        font-size: calc(var(--_s) * .42);}
      .label.val{ font-family:'Cormorant Garamond',Georgia,serif; font-weight:600;
        font-size: calc(var(--_s) * .34); letter-spacing:-.01em; }
      :host([shape="fill"]) .label{ font-size: 34px; }
    </style>
    <div class="orb"><div class="field"></div><div class="label"></div></div>`;

  class AuraOrb extends HTMLElement {
    static get observedAttributes(){ return ['hue','initials','value','size','shape','animate']; }
    connectedCallback(){
      if(!this.shadowRoot){ this.attachShadow({mode:'open'}).appendChild(T.content.cloneNode(true)); }
      this._render();
    }
    attributeChangedCallback(){ if(this.shadowRoot) this._render(); }
    _render(){
      const hue = Number(this.getAttribute('hue')) || 0;
      const size = Number(this.getAttribute('size')) || 44;
      const val = this.getAttribute('value');
      const initials = (this.getAttribute('initials') || '').slice(0,2);
      this.style.setProperty('--h', hue);
      if(this.getAttribute('shape') !== 'fill') this.shadowRoot.host.style.setProperty('--_s', size + 'px');
      const label = this.shadowRoot.querySelector('.label');
      if(val != null){ label.textContent = val; label.classList.add('val'); }
      else { label.textContent = initials.toUpperCase(); label.classList.remove('val'); }
    }
  }
  if(!customElements.get('aura-orb')) customElements.define('aura-orb', AuraOrb);
})();
