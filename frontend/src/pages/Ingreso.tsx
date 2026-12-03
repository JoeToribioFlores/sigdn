import { useState, type FormEvent } from 'react';
import { LogIn } from 'lucide-react';
import { useAuth } from '../lib/auth';
import { Aviso, Boton, Campo } from '../components/ui';

export function Ingreso() {
  const { ingresar } = useAuth();
  const [email, setEmail] = useState('');
  const [clave, setClave] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [ocupado, setOcupado] = useState(false);

  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    setOcupado(true);
    try {
      await ingresar(email.trim(), clave);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setOcupado(false);
    }
  };

  return (
    <div className="ingreso">
      <section className="ingreso__lado">
        <div className="marca" style={{ padding: 0, border: 0 }}>
          <div className="marca__logo" aria-hidden>
            <svg viewBox="0 0 32 32" width="40" height="40"><rect width="32" height="32" rx="6" fill="#fff" fillOpacity=".12" /><path d="M16 6 27 25H5Z" fill="none" stroke="#fff" strokeWidth="2.2" strokeLinejoin="round" /><path d="M16 13v6" stroke="#F87171" strokeWidth="2.2" strokeLinecap="round" /><circle cx="16" cy="22" r="1.3" fill="#F87171" /></svg>
          </div>
          <div><strong>SIGDN</strong><span>COER La Libertad</span></div>
        </div>
        <div>
          <h1>Sistema Inteligente para Gestión de Desastres Naturales</h1>
          <p>Coordinación de personal de emergencia y abastecimiento humanitario, con apoyo de inteligencia artificial para priorizar y asignar.</p>
        </div>
        <span style={{ fontSize: 13, color: '#8fa7c2' }}>Proyecto académico · Universidad Privada Antenor Orrego</span>
      </section>
      <section className="ingreso__form">
        <form className="ingreso__caja" onSubmit={enviar}>
          <div>
            <h2>Iniciar sesión</h2>
            <p>Ingrese con su cuenta institucional.</p>
          </div>
          {error && <Aviso>{error}</Aviso>}
          <Campo etiqueta="Correo electrónico">
            <input className="entrada" type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
          </Campo>
          <Campo etiqueta="Contraseña">
            <input className="entrada" type="password" autoComplete="current-password" required value={clave} onChange={(e) => setClave(e.target.value)} />
          </Campo>
          <Boton type="submit" cargando={ocupado} icono={<LogIn size={17} />}>Ingresar</Boton>
        </form>
      </section>
    </div>
  );
}
