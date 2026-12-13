import React from 'react';

interface ConfirmModalProps {
  open: boolean;
  title: string;
  message: string;
  confirmText?: string;
  destructive?: boolean;
  busy?: boolean;
  onCancel: () => void;
  onConfirm: () => void;
}

export const ConfirmModal: React.FC<ConfirmModalProps> = ({
  open,
  title,
  message,
  confirmText = 'Xác nhận',
  destructive = false,
  busy = false,
  onCancel,
  onConfirm,
}) => {
  if (!open) return null;
  return (
    <div className="backdrop" onClick={busy ? undefined : onCancel}>
      <div className="modal stack" onClick={(e) => e.stopPropagation()}>
        <h3 style={{ margin: 0, fontSize: 18 }}>{title}</h3>
        <p style={{ margin: 0, color: 'var(--text-secondary)', fontSize: 13.5, lineHeight: 1.5 }}>{message}</p>
        <div className="row" style={{ justifyContent: 'flex-end', marginTop: 6 }}>
          <button className="btn" disabled={busy} onClick={onCancel}>
            Hủy
          </button>
          <button
            className={`btn ${destructive ? 'btn-danger' : 'btn-primary'}`}
            disabled={busy}
            onClick={onConfirm}
          >
            {busy ? 'Đang xử lý...' : confirmText}
          </button>
        </div>
      </div>
    </div>
  );
};
