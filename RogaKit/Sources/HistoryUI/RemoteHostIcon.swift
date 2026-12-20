import GitCore
import IconUI

extension RemoteHost {
    /// The mark that stands for what a remote is on (decision 201). The sites'
    /// own marks belong to them, so taking one out means giving its case the
    /// globe here.
    public var icon: Icon {
        switch self {
        case .gitHub: .github
        case .gitLab: .gitlab
        case .bitbucket: .bitbucket
        case .web: .globe
        case .server: .server
        case .folder: .folder
        case .unknown: .remote
        }
    }
}
